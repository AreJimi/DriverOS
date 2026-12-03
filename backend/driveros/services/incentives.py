"""Incentive eligibility, exposure, and payout services
(SKILL.md sections 3.6, 3.7).

Eligibility is evaluated server-side and reproducible for a given rule
version and input snapshot. Duplicate/conflicting offers are prevented
where policy disallows them. Payouts are idempotent via a unique
idempotency key.
"""

from __future__ import annotations

import datetime as dt
import uuid

from django.db import transaction
from django.utils import timezone

from driveros.models import (
    Driver,
    DriverOffer,
    EligibilityOutcome,
    Incentive,
    IncentiveEligibility,
    IncentivePayout,
    IncentiveStatus,
    OfferEventType,
    OfferEvent,
    OfferStatus,
    PayoutStatus,
)
from driveros.services.metrics import activity_summary

ELIGIBILITY_RULE_VERSION = 'eligibility-rules-v1'


def evaluate_eligibility(
    driver: Driver, incentive: Incentive, now=None
) -> IncentiveEligibility:
    """Evaluate and persist one eligibility decision.

    Reproducible: the input snapshot and rule version are stored with
    the outcome, so re-running the same rule version against the same
    snapshot yields the same result.
    """
    now = now or timezone.now()
    reasons: list[str] = []
    eligible = True

    # Status and time window.
    if incentive.status not in (IncentiveStatus.APPROVED, IncentiveStatus.LIVE):
        eligible = False
        reasons.append(f'incentive_status_{incentive.status}')
    if now < incentive.starts_at:
        eligible = False
        reasons.append('before_start')
    if now > incentive.deadline_at:
        eligible = False
        reasons.append('past_deadline')

    # Market applicability.
    if incentive.markets and driver.city not in incentive.markets:
        eligible = False
        reasons.append(f'market_mismatch_{driver.city}')

    # Segment applicability (primary segment only).
    if incentive.segments:
        latest = driver.segment_assignments.order_by('-effective_date').first()
        segment = latest.segment if latest else None
        if segment not in incentive.segments:
            eligible = False
            reasons.append(f'segment_mismatch_{segment or "none"}')

    # Target-based criteria, e.g. {"min_completed_trips": 10}.
    criteria = incentive.qualifying_criteria or {}
    snapshot: dict = {
        'evaluated_at': now.isoformat(),
        'driver_city': driver.city,
        'driver_segment': (
            driver.segment_assignments.order_by('-effective_date').first().segment
            if driver.segment_assignments.exists()
            else None
        ),
    }
    if criteria.get('min_completed_trips') is not None:
        window_days = int(incentive.measurement_window_days)
        end = now.date()
        start = end - dt.timedelta(days=window_days - 1)
        summary = activity_summary(driver, start, end)
        snapshot['completed_trips_in_window'] = summary.completed_trips
        snapshot['window'] = {'start': start.isoformat(), 'end': end.isoformat()}
        if summary.completed_trips < int(criteria['min_completed_trips']):
            eligible = False
            reasons.append(
                f"insufficient_trips_{summary.completed_trips}_of_{criteria['min_completed_trips']}"
            )

    # Exclusions, e.g. {"had_offer_before": true}.
    exclusions = incentive.exclusions or {}
    if exclusions.get('had_offer_before'):
        if DriverOffer.objects.filter(driver=driver, incentive=incentive).exists():
            eligible = False
            reasons.append('already_had_offer')

    return IncentiveEligibility.objects.create(
        incentive=incentive,
        driver=driver,
        outcome=(
            EligibilityOutcome.ELIGIBLE if eligible else EligibilityOutcome.INELIGIBLE
        ),
        rule_version=ELIGIBILITY_RULE_VERSION,
        evaluated_at=now,
        input_snapshot=snapshot,
        reasons=reasons,
    )


@transaction.atomic
def create_offer(driver: Driver, incentive: Incentive) -> tuple[DriverOffer | None, str]:
    """Create a DriverOffer if policy permits; prevent duplicates.

    Returns ``(offer, reason)`` where reason explains a refusal.
    """
    if DriverOffer.objects.filter(incentive=incentive, driver=driver).exists():
        return None, 'duplicate_offer'

    latest = evaluate_eligibility(driver, incentive)
    if latest.outcome != EligibilityOutcome.ELIGIBLE:
        return None, 'ineligible:' + ','.join(latest.reasons)

    offer = DriverOffer.objects.create(incentive=incentive, driver=driver)
    OfferEvent.objects.create(
        offer=offer,
        event_type=OfferEventType.CREATED,
        occurred_at=timezone.now(),
        source='backend',
        dedup_key=f'offer-created-{offer.pk}',
    )
    return offer, 'created'


def record_offer_event(
    offer: DriverOffer, event_type: str, occurred_at, source: str = '',
    dedup_key: str | None = None, payload: dict | None = None,
) -> tuple[OfferEvent | None, bool]:
    """Append an exposure event; duplicate dedup keys are rejected.

    Returns ``(event, created)``. "Viewed" is never inferred from
    delivery — only explicit events set the viewed timestamp.
    """
    dedup_key = dedup_key or f'offer-{offer.pk}-{event_type}-{occurred_at.isoformat()}'
    try:
        event = OfferEvent.objects.create(
            offer=offer,
            event_type=event_type,
            occurred_at=occurred_at,
            source=source,
            dedup_key=dedup_key,
            payload=payload or {},
        )
    except Exception:
        return None, False  # duplicate ingestion

    status_map = {
        OfferEventType.SENT: OfferStatus.SENT,
        OfferEventType.VIEWED: OfferStatus.VIEWED,
        OfferEventType.ACCEPTED: OfferStatus.ACCEPTED,
        OfferEventType.TARGET_COMPLETED: OfferStatus.COMPLETED,
        OfferEventType.TARGET_MISSED: OfferStatus.MISSED,
        OfferEventType.CANCELLED: OfferStatus.CANCELLED,
        OfferEventType.EXPIRED: OfferStatus.EXPIRED,
    }
    new_status = status_map.get(event_type)
    if new_status:
        offer.status = new_status
        if event_type == OfferEventType.SENT and offer.sent_at is None:
            offer.sent_at = occurred_at
        if event_type == OfferEventType.VIEWED and offer.viewed_at is None:
            offer.viewed_at = occurred_at
        if event_type == OfferEventType.ACCEPTED and offer.accepted_at is None:
            offer.accepted_at = occurred_at
        if event_type in (OfferEventType.TARGET_COMPLETED, OfferEventType.TARGET_MISSED,
                          OfferEventType.CANCELLED, OfferEventType.EXPIRED):
            offer.closed_at = occurred_at
        offer.save()
    return event, True


@transaction.atomic
def approve_payout(offer: DriverOffer, amount, approved_by, currency: str = 'IRR') -> tuple[IncentivePayout | None, str]:
    """Approve a payout with idempotency protection.

    A payout is created once per offer; repeated calls return the
    existing payout instead of duplicating money movement.
    """
    if IncentivePayout.objects.filter(offer=offer).exists():
        existing = IncentivePayout.objects.get(offer=offer)
        return existing, 'already_exists'

    if offer.status != OfferStatus.COMPLETED:
        return None, f'offer_not_completed_{offer.status}'

    # Enforce the payout cap when configured.
    cap = offer.incentive.payout_cap
    if cap is not None and amount > cap:
        amount = cap

    payout = IncentivePayout.objects.create(
        offer=offer,
        amount=amount,
        currency=currency,
        status=PayoutStatus.APPROVED,
        idempotency_key=f'payout-{offer.pk}-{uuid.uuid4().hex[:12]}',
        approved_by=approved_by,
    )
    offer.status = OfferStatus.APPROVED_FOR_PAYOUT
    offer.save()
    return payout, 'approved'


@transaction.atomic
def mark_payout_paid(payout: IncentivePayout, paid_at=None) -> IncentivePayout:
    """Mark a payout paid and update the offer + cost-to-Snapp actuals."""
    if payout.status == PayoutStatus.PAID:
        return payout  # idempotent
    paid_at = paid_at or timezone.now()
    payout.status = PayoutStatus.PAID
    payout.paid_at = paid_at
    payout.save()

    offer = payout.offer
    offer.status = OfferStatus.PAID
    offer.save()

    incentive = offer.incentive
    incentive.cost_to_snapp_paid = (incentive.cost_to_snapp_paid or 0) + payout.amount
    incentive.save()
    return payout
