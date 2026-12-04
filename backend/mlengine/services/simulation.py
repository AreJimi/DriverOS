"""Simulated retention campaigns on the trained churn model.

The simulation answers the demo question: *what if we spent the
incentive budget the way the model says instead of the way the last
campaigns did?* It reuses the dataset's own economics (the actual cost
of last campaigns, each driver's monthly commission) and the shared
offer guard from :mod:`mlengine.services.offers`.

Every run is stored with its policy and per-driver assignment so it can
be replayed, compared, or rolled back (``status`` flips to
``rolled_back`` and the dashboard restores its decision checkpoint).
``use_llm`` lets a selected LLM driver pick offers: instantly for the
offline rule engine, capped to the riskiest few drivers for remote
providers so a live demo never waits on a network.
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor

from django.utils import timezone

from mlengine.models import ModelVersion, SimulationRun
from mlengine.services.offers import (
    driver_monthly_commission,
    evaluate_all_offers,
)

# Probability bands for targeting policies.
BANDS = {'high': (0.6, 1.01), 'medium_and_high': (0.35, 1.01), 'all': (0.0, 1.01)}

# Remote LLM calls are capped: a demo cannot wait on 200 network round-trips.
REMOTE_LLM_CAP = 8


def run_simulation(
    documents: list[dict],
    model_version: ModelVersion,
    policy: dict | None = None,
    label: str = '',
) -> SimulationRun:
    """Simulate an ML-targeted incentive campaign and persist it.

    ``policy``:
      - ``target``: 'high' | 'medium_and_high' | 'all' (active drivers)
      - ``p_threshold``: explicit probability cutoff, overrides ``target``
      - ``budget_cap``: max total cost in Toman (0 = no cap)
      - ``use_llm``: let the selected LLM driver pick each offer
      - ``llm_id``: which LLM driver (only when ``use_llm``)
    """
    policy = policy or {}
    target = str(policy.get('target') or 'medium_and_high')
    threshold = float(policy.get('p_threshold') or 0)
    if threshold <= 0:
        low, _high = BANDS.get(target, BANDS['medium_and_high'])
        threshold = low
    budget_cap = int(policy.get('budget_cap') or 0)
    use_llm = bool(policy.get('use_llm'))
    llm_id = str(policy.get('llm_id') or 'local-rules')

    probability_by_id = {
        pred['driver_id']: pred['p'] for pred in model_version.predictions or []
    }

    def rule_pick(doc: dict, p: float) -> tuple[dict | None, list[dict]]:
        """Guard-ranked default offer, with the cheapest-safe fallback."""
        offers = evaluate_all_offers(doc, p)
        chosen = offers[0] if offers else None
        if chosen is None or chosen['cost'] <= 0:
            return None, offers
        if not chosen['guard_ok']:
            # Guard veto: try the cheapest safe offer instead of dropping
            # the driver entirely (SKILL.md: cheapest retention action).
            safe = [o for o in offers if o['guard_ok']]
            if not safe:
                return None, offers
            chosen = min(safe, key=lambda o: o['cost'])
        return chosen, offers

    targeted: list[dict] = []
    spent = 0
    skipped_budget = 0
    llm_picked: dict[int, dict] = {}
    llm_simulated = False
    llm_tokens = {'prompt': 0, 'completion': 0, 'total': 0,
                  'calls': 0, 'latency_ms': 0}

    if use_llm:
        from mlengine.services import llm_agent

        # Decide per driver. The offline rule engine answers instantly for
        # everyone; a remote provider is capped to the riskiest drivers so
        # the request returns in demo-friendly time (missing keys fall back
        # to the rule engine and are labelled as simulated).
        candidates = [
            (doc, probability_by_id[doc.get('id')])
            for doc in documents
            if str(doc.get('st') or '') == 'Active'
            and doc.get('id') in probability_by_id
            and probability_by_id[doc.get('id')] >= threshold
        ]
        candidates.sort(key=lambda pair: -pair[1])
        is_remote = llm_id != 'local-rules'
        llm_docs = candidates if not is_remote else candidates[:REMOTE_LLM_CAP]
        with ThreadPoolExecutor(max_workers=4) as pool:
            decisions = list(pool.map(
                lambda pair: llm_agent.select_offer(
                    pair[0], pair[1], llm_id=llm_id, persist=False),
                llm_docs,
            ))
        for (doc, p), decision in zip(llm_docs, decisions):
            if decision.get('simulated'):
                llm_simulated = True
            u = decision.get('usage') or {}
            llm_tokens['prompt'] += u.get('prompt') or 0
            llm_tokens['completion'] += u.get('completion') or 0
            llm_tokens['total'] += u.get('total') or 0
            llm_tokens['calls'] += 1
            llm_tokens['latency_ms'] += u.get('latency_ms') or 0
            offer = decision.get('offer') or {}
            if decision.get('ok') and offer.get('guard_ok') and offer.get('cost', 0) > 0:
                llm_picked[doc.get('id')] = offer

    for doc in documents:
        if str(doc.get('st') or '') != 'Active':
            continue  # blocked accounts: distinct case, never targeted
        driver_id = doc.get('id')
        p = probability_by_id.get(driver_id)
        if p is None:
            continue
        if p < threshold:
            continue
        chosen, _offers = rule_pick(doc, p)
        picked_by = 'rule'
        if driver_id in llm_picked:
            chosen = llm_picked[driver_id]
            picked_by = f'llm:{llm_id}'
        if chosen is None or chosen['cost'] <= 0:
            continue
        if budget_cap and spent + chosen['cost'] > budget_cap:
            skipped_budget += 1
            continue
        spent += chosen['cost']
        targeted.append({
            'driver_id': driver_id,
            'city': doc.get('city'),
            'segment': doc.get('seg'),
            'p': round(p, 4),
            'offer_id': chosen['id'],
            'offer_name': chosen['name'],
            'cost': chosen['cost'],
            'value': chosen['value'],
            'monthly_commission': chosen['monthly_commission'],
            'guard_ok': chosen['guard_ok'],
            'picked_by': picked_by,
        })


    # Baseline: what the dataset says was actually spent in the last
    # campaign window, including offers that broke the commission rule.
    paid = [d for d in documents if (d.get('cost') or 0) > 0]
    baseline_cost = sum(int(d['cost']) for d in paid)
    overpaid = [d for d in paid if driver_monthly_commission(d) < int(d['cost'])]
    overpaid_excess = sum(
        int(d['cost']) - driver_monthly_commission(d) for d in overpaid
    )

    sim_cost = sum(t['cost'] for t in targeted)
    sim_value = sum(t['value'] for t in targeted)
    per_offer: dict[str, int] = {}
    per_segment: dict[str, dict] = {}
    for t in targeted:
        per_offer[t['offer_id']] = per_offer.get(t['offer_id'], 0) + 1
        seg = per_segment.setdefault(
            t['segment'] or 'Unknown',
            {'targeted': 0, 'cost': 0, 'value': 0},
        )
        seg['targeted'] += 1
        seg['cost'] += t['cost']
        seg['value'] += t['value']

    results = {
        'generated_at': timezone.now().isoformat(),
        'model': {
            'id': model_version.pk,
            'name': model_version.name,
            'version': model_version.version,
            'auc': (model_version.metrics or {}).get('auc'),
        },
        'policy': {
            'target': target,
            'p_threshold': threshold,
            'budget_cap': budget_cap,
            'use_llm': use_llm,
            'llm_id': llm_id if use_llm else '',
            'llm_drivers': len(llm_picked),
            'llm_simulated': llm_simulated,
            'llm_cap': REMOTE_LLM_CAP if (use_llm and llm_id != 'local-rules') else None,
        },
        'simulated': {
            'targeted': len(targeted),
            'cost': sim_cost,
            'expected_retained_value': sim_value,
            'roi': round(sim_value / sim_cost, 2) if sim_cost else 0,
            'skipped_by_budget': skipped_budget,
            'per_offer': per_offer,
            'llm_tokens': dict(llm_tokens) if use_llm else None,
        },
        'current': {
            'paid_drivers': len(paid),
            'cost': baseline_cost,
            'overpaid_drivers': len(overpaid),
            'overpaid_excess': overpaid_excess,
        },
        'comparison': {
            'cost_delta': baseline_cost - sim_cost,
            'roi_vs_current': (
                sim_value / max(sim_cost, 1)
            ) if sim_cost else 0,
        },
        'per_segment': per_segment,
        'assignments': targeted,
    }

    run = SimulationRun.objects.create(
        label=label or f'p>={threshold:.2f} · {len(targeted)} drivers',
        policy=results['policy'],
        model_version=model_version,
        results=results,
    )
    return run


def rollback_simulation(run_id: int) -> SimulationRun:
    """Mark a simulation rolled back so the audit trail records the undo.

    The dashboard separately restores its own decision checkpoint (the
    approvals created from this run); both sides record the rollback.
    """
    run = SimulationRun.objects.get(pk=run_id)
    run.status = 'rolled_back'
    run.save(update_fields=['status'])
    return run
