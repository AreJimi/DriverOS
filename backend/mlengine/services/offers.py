"""Incentive economics shared by the simulator and the LLM offer driver.

This is the backend twin of the presentation dashboard's ``OFFERS`` list
and ``evalOffer()``: same catalog, same cost formulas, same guard. The
one business rule from the project description lives here — **an
incentive must never cost more than the driver's monthly commission to
Snapp**, and its expected value must cover its cost.

Costs in Toman are planning assumptions; ``lift`` values are labelled
assumptions too (SKILL.md: never present assumptions as measured facts).
"""

from __future__ import annotations

import math

SEVERITY = {'high': 3, 'medium': 2, 'low': 1}


def _round_cost(value: float) -> int:
    return int(math.ceil(max(value, 0) / 1000.0)) * 1000


def driver_weekly_baseline(d: dict) -> float:
    """The dashboard's ``wk7``: normal weekly rides at the driver's pace."""
    return max(float(d.get('r30') or 0), float(d.get('rp30') or 0)) / 4.3


def driver_monthly_commission(d: dict) -> int:
    """Monthly commission to Snapp at the driver's normal pace (``contrib``)."""
    rate = float(d.get('rate') or 0)
    comm = float(d.get('comm') or 0)
    pace = float(d.get('rp30') or 0) * float(d.get('fare') or 0) * rate
    return int(max(comm, pace))


def driver_target_trips(d: dict) -> int:
    """Reachable weekly target: 60% of a normal week, minimum 3 trips."""
    return max(3, round(driver_weekly_baseline(d) * 0.6))


def driver_needs(d: dict) -> set[str]:
    """Everything the offer should answer: pains, churn reasons, open
    tickets, and the driver's stated incentive preference."""
    needs: set[str] = set()
    for pain in d.get('pain') or []:
        if pain and pain[0]:
            needs.add(str(pain[0]))
    for reason in d.get('why') or []:
        if reason and reason[0]:
            needs.add(str(reason[0]))
    for ticket in d.get('tix') or []:
        if ticket and ticket[0] and str(ticket[2] if len(ticket) > 2 else '') != 'resolved':
            needs.add(str(ticket[0]))
    if d.get('pref'):
        needs.add(str(d['pref']))
    return needs



OFFERS: list[dict] = [
    {
        'id': 'comm_zone',
        'name': 'Commission-free peak hours',
        'tags': ['low_fare', 'earnings', 'earnings_drop', 'per_trip_bonus'],
        'desc': "0% commission for 3 days on peak-hour trips (7 to 10 AM, "
                "5 to 8 PM) in the driver's city zone.",
        'cost': lambda d: float(d.get('fare') or 0)
                          * min(12, driver_weekly_baseline(d) * 0.35)
                          * float(d.get('rate') or 0),
        'card': 'No commission on peak-hour trips for 3 days',
    },
    {
        'id': 'comm_vol',
        'name': 'Commission-free after target',
        'tags': ['low_fare', 'earnings', 'per_trip_bonus'],
        'desc': "Commission waived on every trip after a weekly target set "
                "from the driver's normal week.",
        'cost': lambda d: float(d.get('fare') or 0)
                          * max(0, driver_weekly_baseline(d) * 0.4)
                          * float(d.get('rate') or 0),
        'card': 'Hit the weekly target, then keep 100% of every fare',
    },
    {
        'id': 'bonus',
        'name': 'Reachable-target bonus',
        'tags': ['incentive_mismatch', 'ineffective_incentives', 'scheduling',
                 'cash', 'weekly_target'],
        'desc': 'Cash bonus for a target the driver can reach (60% of a '
                'normal week), in their preferred hours.',
        'cost': lambda d: min(300000, 40000 + driver_weekly_baseline(d) * 4000),
        'card': 'Finish the reachable target in 7 days, get a cash bonus',
    },
    {
        'id': 'fuel',
        'name': 'Fuel quota top-up',
        'tags': ['fuel', 'fuel_cost', 'fuel_discount'],
        'desc': 'Extra fuel quota credit after a reachable trip target, '
                'paid with the next settlement.',
        'cost': lambda d: 260000,
        'card': 'Do the target trips, get a fuel quota top-up',
    },
]

def left_for_another_job(d: dict) -> bool:
    """Recorded churn reasons say the driver left for work or moved."""
    return any(
        reason and reason[0] in ('another_job', 'moved_city')
        for reason in (d.get('why') or [])
    )


OFFERS += [
    {
        'id': 'parts',
        'name': 'Spare-parts discount',
        'tags': ['vehicle_wear', 'vehicle_issue'],
        'desc': '20% off at partner parts shops, co-funded 50/50 with the '
                'partner.',
        'cost': lambda d: 150000,
        'card': '20% off spare parts at partner shops this month',
    },
    {
        'id': 'carfix',
        'name': 'Carfix service discount',
        'tags': ['vehicle_wear', 'vehicle_issue'],
        'desc': 'Discounted service visit at Carfix; Snapp pays only its '
                'subsidy share.',
        'cost': lambda d: 120000,
        'card': 'Discounted Carfix service, book this week',
    },
    {
        'id': 'snapp_pay',
        'name': 'SnappPay financing',
        'tags': ['vehicle_wear', 'vehicle_issue'],
        'desc': 'Bank loan or Buy Now, Pay Later (BNPL) for eligible '
                'expenses. Demo assumes a 50,000 Toman partner subsidy per '
                'offer. Financing approval is handled by the provider.',
        'cost': lambda d: 50000,
        'card': 'Explore SnappPay bank loan and BNPL options',
    },
    {
        'id': 'call',
        'name': 'Rescue call within 24h',
        'tags': ['support_issue', 'platform_issue', 'vehicle_issue',
                 'payout_issue', 'app_bug', 'account_block'],
        'desc': 'An ops agent calls within 24 hours to fix the open ticket '
                'or book a repair.',
        'cost': lambda d: 35000,
        'card': 'An agent will call you today to get you back on the road',
    },
]

OFFER_BY_ID = {offer['id']: offer for offer in OFFERS}


def evaluate_offer(d: dict, offer: dict, churn_probability: float) -> dict:
    """One offer vs one driver: cost, need fit, expected value, guards.

    ``value`` uses the ML churn probability where the dashboard uses the
    dataset's risk score: value = p × lift × monthly commission.
    """
    cost = _round_cost(offer['cost'](d))
    needs = driver_needs(d)
    fit = sum(1 for tag in offer['tags'] if tag in needs)
    lift = (0.10 + 0.12 * min(fit, 2)) * (0.3 if left_for_another_job(d) else 1.0)
    contrib = driver_monthly_commission(d)
    value = int(round(churn_probability * lift * contrib))
    g1 = cost <= contrib
    g2 = value >= cost
    return {
        'id': offer['id'],
        'name': offer['name'],
        'desc': offer['desc'],
        'card': offer['card'],
        'tags': list(offer['tags']),
        'cost': cost,
        'fit': fit,
        'lift': round(lift, 3),
        'value': value,
        'net': value - cost,
        'monthly_commission': contrib,
        'passes_commission_ceiling': g1,
        'value_covers_cost': g2,
        'guard_ok': g1 and g2,
    }


def evaluate_all_offers(d: dict, churn_probability: float) -> list[dict]:
    """All offers with positive cost for a driver, dashboard ordering:
    safe first, then need fit, then net value."""
    offers = [
        evaluate_offer(d, offer, churn_probability)
        for offer in OFFERS
    ]
    offers = [o for o in offers if o['cost'] > 0]
    offers.sort(
        key=lambda o: (not o['guard_ok'], -o['fit'], -o['net'])
    )
    return offers


def best_offer(d: dict, churn_probability: float) -> dict | None:
    """The dashboard's ``best``: first entry of the ordered offer list."""
    offers = evaluate_all_offers(d, churn_probability)
    return offers[0] if offers else None
