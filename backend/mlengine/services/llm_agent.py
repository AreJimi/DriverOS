"""Selectable LLM offer-drivers (SKILL.md section 6).

A *driver* here is an agent that looks at one driver's brief and picks
the retention offer. The dashboard lets the operator choose which LLM
plays that role; every choice is validated against the same business
guard as the rule engine, logged to ``AgentDecision``, and can be
rolled back with the rest of a campaign.

Providers are used only when their API key is configured in the
environment. Without a key (or when the provider is unreachable), the
local reasoning engine answers instead and the response is clearly
labelled ``simulated`` — the demo keeps working fully offline, and no
unverifiable "model output" is invented (SKILL.md 6.3, 14).
"""

from __future__ import annotations

import json
import os
import re
import time
import urllib.request

from django.utils import timezone

from mlengine.models import AgentDecision
from mlengine.services.offers import (
    OFFER_BY_ID,
    best_offer,
    driver_monthly_commission,
    driver_needs,
    driver_target_trips,
    evaluate_all_offers,
    left_for_another_job,
)

REQUEST_TIMEOUT = 8  # seconds; a demo cannot hang on a provider


def _lab(key: str) -> str:
    return str(key or '').replace('_', ' ')


class LLMDescriptor:
    def __init__(self, llm_id: str, label: str, provider: str,
                 env_keys: tuple[str, ...], notes: str):
        self.id = llm_id
        self.label = label
        self.provider = provider
        self.env_keys = env_keys
        self.notes = notes

    @property
    def available(self) -> bool:
        if self.id == 'local-rules':
            return True
        return any(os.environ.get(key) for key in self.env_keys)


REGISTRY: list[LLMDescriptor] = [
    LLMDescriptor(
        'local-rules', 'Rule engine (offline)', 'local', (),
        'Deterministic rules: need fit, guard, cheapest safe offer. '
        'Always available; no data leaves the machine.',
    ),
    LLMDescriptor(
        'zai-glm', 'Z.ai GLM', 'z.ai', ('ZAI_API_KEY', 'ZHIPUAI_API_KEY'),
        'Requests need ZAI_API_KEY or ZHIPUAI_API_KEY; otherwise the '
        'local rule engine answers, labelled as simulated.',
    ),
    LLMDescriptor(
        'openai-gpt-4o-mini', 'OpenAI GPT-4o mini', 'openai',
        ('OPENAI_API_KEY',),
        'Requests need OPENAI_API_KEY; otherwise the local rule engine '
        'answers, labelled as simulated.',
    ),
    LLMDescriptor(
        'anthropic-claude-sonnet', 'Anthropic Claude Sonnet', 'anthropic',
        ('ANTHROPIC_API_KEY',),
        'Requests need ANTHROPIC_API_KEY; otherwise the local rule '
        'engine answers, labelled as simulated.',
    ),
    LLMDescriptor(
        'google-gemini-flash', 'Google Gemini Flash', 'google',
        ('GEMINI_API_KEY', 'GOOGLE_API_KEY'),
        'Requests need GEMINI_API_KEY or GOOGLE_API_KEY; otherwise the '
        'local rule engine answers, labelled as simulated.',
    ),
    LLMDescriptor(
        'snapp-glm', 'Snapp AI · GLM 5.3 Flash', 'snapp', ('AI_API_KEY',),
        'The Snapp AI gateway (OpenAI-compatible). Token usage per '
        'decision is reported next to every answer.',
    ),
]

REGISTRY_BY_ID = {entry.id: entry for entry in REGISTRY}


def available_agents() -> list[dict]:
    return [
        {
            'id': entry.id,
            'label': entry.label,
            'provider': entry.provider,
            'available': entry.available,
            'notes': entry.notes,
        }
        for entry in REGISTRY
    ]


# ---------------------------------------------------------------------------
# Driver brief (privacy-safe: facts only, no identifiers beyond city)

def build_brief(doc: dict, churn_probability: float) -> dict:
    """Compact, non-identifying brief for an offer driver."""
    needs = driver_needs(doc)
    open_tickets = [
        _lab(t[0]) for t in (doc.get('tix') or [])
        if t and len(t) > 2 and t[2] != 'resolved'
    ]
    pains = [
        {'need': _lab(p[0]), 'severity': str(p[1] or 'medium'),
         'source': _lab(p[2] if len(p) > 2 else '')}
        for p in (doc.get('pain') or []) if p
    ]
    return {
        'city': doc.get('city'),
        'segment': doc.get('seg'),
        'days_since_last_trip': doc.get('last'),
        'churn_probability': round(churn_probability, 3),
        'rides_last_30': doc.get('r30'),
        'rides_prev_30': doc.get('rp30'),
        'monthly_commission_toman': driver_monthly_commission(doc),
        'net_income_last_30_toman': doc.get('net'),
        'preferred_incentive': _lab(doc.get('pref') or ''),
        'preferred_hours': doc.get('time'),
        'target_trips_per_week': driver_target_trips(doc),
        'pains': pains,
        'recorded_churn_reasons': [_lab(w[0]) for w in (doc.get('why') or []) if w],
        'open_support_tickets': open_tickets,
        'past_churn_episodes': doc.get('ep'),
        'needs_tags': sorted(needs),
        'left_for_another_job': left_for_another_job(doc),
    }


def _prompt(brief: dict, candidates: list[dict]) -> str:
    offer_lines = '\n'.join(
        f"- id: {o['id']} | {o['name']} | cost {o['cost']} T | "
        f"value {o['value']} T | need tags: {', '.join(o['tags'])}"
        for o in candidates
    )
    return (
        'You are the offer driver for a ride-hailing retention team. Pick '
        'exactly ONE offer for this driver.\n'
        'Hard business rule: an incentive must never cost more than the '
        "driver's monthly commission to the platform, and its expected "
        'value must cover its cost.\n'
        'Answer with strict JSON only: '
        '{"offer_id": str, "confidence": 0-1, "reasoning": str (max 60 words)}\n\n'
        f"DRIVER BRIEF\n{json.dumps(brief, ensure_ascii=False)}\n\n"
        f'CANDIDATE OFFERS (already guard-checked)\n{offer_lines}\n'
    )


# ---------------------------------------------------------------------------
# Provider adapters. Each returns raw text, or raises with a clear note.

def _post_json(url: str, headers: dict, payload: dict,
               timeout: int = REQUEST_TIMEOUT) -> dict:
    request = urllib.request.Request(
        url,
        data=json.dumps(payload).encode('utf-8'),
        headers={'Content-Type': 'application/json', **headers},
        method='POST',
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.loads(response.read().decode('utf-8'))


def _normalise_usage(data: dict) -> dict:
    """Extract token usage from any provider's response shape."""
    usage = data.get('usage') or {}
    if usage:
        return {
            'prompt': usage.get('prompt_tokens', usage.get('input_tokens')),
            'completion': usage.get('completion_tokens', usage.get('output_tokens')),
            'total': usage.get('total_tokens'),
            'cost_usd': ((usage.get('cost') or {}).get('total_cost')
                         if isinstance(usage.get('cost'), dict) else None),
        }
    meta = data.get('usageMetadata') or {}
    if meta:
        return {
            'prompt': meta.get('promptTokenCount'),
            'completion': meta.get('candidatesTokenCount'),
            'total': meta.get('totalTokenCount'),
            'cost_usd': None,
        }
    return {}


def _call_openai_compatible(endpoint: str, model: str, api_key: str,
                            prompt: str) -> dict:
    return _post_json(
        endpoint,
        {'Authorization': f'Bearer {api_key}'},
        {
            'model': model,
            'messages': [{'role': 'user', 'content': prompt}],
            'temperature': 0.2,
            'max_tokens': 300,
        },
    )


def _parse_json_answer(text: str) -> dict:
    """Parse the provider's answer, tolerating prose around the JSON."""
    text = text.strip()
    start = text.find('{')
    end = text.rfind('}')
    if start >= 0 and end > start:
        try:
            return json.loads(text[start:end + 1])
        except json.JSONDecodeError:
            pass  # fall through to the tolerant regex parse
    offer = re.search(r'"offer_id"\s*:\s*"([^"]+)"', text)
    if not offer:
        raise ValueError('no offer_id in provider answer')
    answer: dict = {'offer_id': offer.group(1)}
    conf = re.search(r'"confidence"\s*:\s*([0-9]+(?:\.[0-9]+)?)', text)
    if conf:
        answer['confidence'] = conf.group(1)
    reason = re.search(r'"reasoning"\s*:\s*"((?:[^"\\]|\\.)*)"', text)
    if reason:
        answer['reasoning'] = (reason.group(1)
                               .replace('\\n', ' ').replace('\\"', '"'))
    return answer


# ---------------------------------------------------------------------------
# Local reasoning engine (the always-available fallback "driver")

def _rule_engine_reasoning(doc: dict, brief: dict, chosen: dict,
                           candidates: list[dict]) -> str:
    need = brief['preferred_incentive'] or (
        brief['needs_tags'][0] if brief['needs_tags'] else 'unknown need')
    reasons = [f'main need: {need}']
    if brief['open_support_tickets']:
        reasons.append('open ticket needs a human touch')
    if brief['left_for_another_job']:
        reasons.append('recorded reason says they left for work — low lift')
    reasons.append(
        f'cost {chosen["cost"]:,} T vs monthly commission '
        f'{chosen["monthly_commission"]:,} T')
    reasons.append(
        f'expected value {chosen["value"]:,} T '
        f'({chosen["lift"]:.2f} lift on churn probability '
        f'{brief["churn_probability"]:.2f})')
    return 'Rule engine picked "' + chosen['name'] + '": ' + '; '.join(reasons) + '.'


# ---------------------------------------------------------------------------
# The main entry point

def select_offer(doc: dict, churn_probability: float,
                 llm_id: str = 'local-rules',
                 persist: bool = True) -> dict:
    """One LLM (or rule-engine) offer decision, guard-validated and logged.

    The provider only ever sees the privacy-safe brief and the
    guard-checked candidate list; the final answer must pass the same
    business guard, otherwise a guard veto is recorded and the safest
    rule-based offer is used.
    """
    descriptor = REGISTRY_BY_ID.get(llm_id) or REGISTRY_BY_ID['local-rules']
    brief = build_brief(doc, churn_probability)
    candidates = evaluate_all_offers(doc, churn_probability)
    safe = [o for o in candidates if o['guard_ok']]
    fallback = safe[0] if safe else best_offer(doc, churn_probability)

    reasoning = ''
    confidence = None
    simulated = False
    provider_note = ''
    chosen = fallback
    raw: dict = {}
    usage: dict = {}
    model_name = ''
    latency_ms = None

    if descriptor.id == 'local-rules':
        reasoning = (
            _rule_engine_reasoning(doc, brief, chosen, candidates)
            if chosen else 'No offer passes the business guard for this driver.'
        )
        confidence = 0.75 if chosen else 0.0
    else:
        if not descriptor.available:
            simulated = True
            provider_note = (
                f'{descriptor.label} has no API key configured; the local '
                'rule engine answered instead.'
            )
        else:
            started = time.perf_counter()
            for attempt in range(2):  # one retry: gateways throttle under load
                try:
                    text, meta = _dispatch_provider(descriptor, brief, candidates)
                    raw = {'provider_answer': text}
                    usage = meta.get('usage') or {}
                    model_name = meta.get('model') or ''
                    answer = _parse_json_answer(text)
                    candidate_ids = {o['id'] for o in candidates}
                    if answer.get('offer_id') in candidate_ids:
                        chosen = next(
                            o for o in candidates if o['id'] == answer['offer_id'])
                        reasoning = str(answer.get('reasoning') or '')[:600]
                        try:
                            confidence = max(0.0, min(1.0, float(answer.get('confidence'))))
                        except (TypeError, ValueError):
                            confidence = None
                    else:
                        simulated = True
                        provider_note = (
                            f'{descriptor.label} proposed an offer that is not '
                            'guard-checked or unknown; rule engine answered instead.'
                        )
                    break
                except Exception as exc:  # noqa: BLE001 - demo must not hang
                    if attempt == 0:
                        time.sleep(1.5)  # backoff before the single retry
                        continue
                    simulated = True
                    provider_note = (
                        f'{descriptor.label} unreachable ({type(exc).__name__}); '
                        'the local rule engine answered instead.'
                    )
            latency_ms = int((time.perf_counter() - started) * 1000)
        if simulated and chosen is not None and not reasoning:
            reasoning = _rule_engine_reasoning(doc, brief, chosen, candidates)
            if provider_note:
                reasoning = f'{provider_note} ' + reasoning

    if chosen is None:
        return {
            'ok': False,
            'llm': {'id': descriptor.id, 'label': descriptor.label},
            'reasoning': 'No safe offer exists for this driver under the '
                         'business guard; recommend a support call review.',
            'guard': {'ok': False, 'notes': 'every candidate failed the guard'},
            'simulated': simulated,
        }

    guard_notes = []
    if not chosen['passes_commission_ceiling']:
        guard_notes.append('cost exceeds monthly commission')
    if not chosen['value_covers_cost']:
        guard_notes.append('expected value below cost')

    decision = {
        'ok': True,
        'llm': {'id': descriptor.id, 'label': descriptor.label},
        'offer': {
            'id': chosen['id'],
            'name': chosen['name'],
            'desc': chosen['desc'],
            'card': chosen['card'],
            'cost': chosen['cost'],
            'value': chosen['value'],
            'net': chosen['net'],
            'fit': chosen['fit'],
            'lift': chosen['lift'],
            'monthly_commission': chosen['monthly_commission'],
            'guard_ok': chosen['guard_ok'],
        },
        'reasoning': reasoning,
        'confidence': confidence,
        'guard': {
            'ok': chosen['guard_ok'],
            'notes': '; '.join(guard_notes) or
                     'cost within commission; value covers cost',
        },
        'simulated': simulated,
        'brief': brief,
        'candidates_considered': len(candidates),
        'usage': {
            'prompt': usage.get('prompt'),
            'completion': usage.get('completion'),
            'total': usage.get('total'),
            'cost_usd': usage.get('cost_usd'),
            'latency_ms': latency_ms,
        },
        'model': model_name,
    }

    if persist:
        AgentDecision.objects.create(
            driver_id=int(doc.get('id')),
            llm_id=descriptor.id,
            llm_label=descriptor.label,
            model=model_name,
            offer_id=chosen['id'],
            offer_name=chosen['name'],
            reasoning=decision['reasoning'],
            confidence=confidence,
            churn_probability=churn_probability,
            cost=chosen['cost'],
            value=chosen['value'],
            guard_ok=chosen['guard_ok'],
            guard_notes=decision['guard']['notes'],
            simulated=simulated,
            prompt_tokens=usage.get('prompt'),
            completion_tokens=usage.get('completion'),
            total_tokens=usage.get('total'),
            latency_ms=latency_ms,
            raw_response=raw or {'provider_note': provider_note},
        )
    return decision


def _dispatch_provider(descriptor: LLMDescriptor, brief: dict,
                       candidates: list[dict]) -> tuple[str, dict]:
    """Call the provider; returns (answer_text, {usage, model})."""
    prompt = _prompt(brief, candidates)
    if descriptor.id == 'snapp-glm':
        base = (os.environ.get('AI_API_BASE_URL')
                or 'https://ai.snapp.tech/v1').rstrip('/')
        data = _post_json(
            f'{base}/chat/completions',
            {'Authorization': f"Bearer {os.environ.get('AI_API_KEY')}"},
            {
                'model': os.environ.get('AI_API_MODEL', 'zai/glm-5.3-flash'),
                'messages': [{'role': 'user', 'content': prompt}],
                'temperature': 0.2,
                # glm-5.3-flash reasons before answering; leave room for it.
                'max_tokens': 1400,
            },
            timeout=40,
        )
        text = data['choices'][0]['message']['content'] or ''
        return text, {'usage': _normalise_usage(data), 'model': data.get('model', '')}
    if descriptor.id == 'zai-glm':
        key = os.environ.get('ZAI_API_KEY') or os.environ.get('ZHIPUAI_API_KEY')
        data = _post_json(
            'https://api.z.ai/api/paas/v4/chat/completions',
            {'Authorization': f'Bearer {key}'},
            {
                'model': 'glm-4.6',
                'messages': [{'role': 'user', 'content': prompt}],
                'temperature': 0.2,
            },
        )
        text = data['choices'][0]['message']['content'] or ''
        return text, {'usage': _normalise_usage(data), 'model': data.get('model', '')}
    if descriptor.id == 'openai-gpt-4o-mini':
        data = _call_openai_compatible(
            'https://api.openai.com/v1/chat/completions',
            'gpt-4o-mini', os.environ.get('OPENAI_API_KEY'), prompt)
        text = data['choices'][0]['message']['content'] or ''
        return text, {'usage': _normalise_usage(data), 'model': data.get('model', '')}
    if descriptor.id == 'anthropic-claude-sonnet':
        data = _post_json(
            'https://api.anthropic.com/v1/messages',
            {'x-api-key': os.environ.get('ANTHROPIC_API_KEY'),
             'anthropic-version': '2023-06-01'},
            {
                'model': 'claude-sonnet-4-20250514',
                'max_tokens': 300,
                'messages': [{'role': 'user', 'content': prompt}],
            },
        )
        text = data['content'][0]['text'] or ''
        return text, {'usage': _normalise_usage(data), 'model': data.get('model', '')}
    if descriptor.id == 'google-gemini-flash':
        key = os.environ.get('GEMINI_API_KEY') or os.environ.get('GOOGLE_API_KEY')
        data = _post_json(
            'https://generativelanguage.googleapis.com/v1beta/models/'
            f'gemini-2.0-flash:generateContent?key={key}',
            {},
            {'contents': [{'parts': [{'text': prompt}]}]},
        )
        text = data['candidates'][0]['content']['parts'][0]['text'] or ''
        return text, {'usage': _normalise_usage(data), 'model': 'gemini-2.0-flash'}
    raise ValueError(f'unknown provider {descriptor.id}')

