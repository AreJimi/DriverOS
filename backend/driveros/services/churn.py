"""Churn and lifecycle evaluation (SKILL.md section 3.4).

Lifecycle states: healthy -> declining -> approaching threshold ->
churned -> reactivated. The default threshold is 14 days without a
completed trip, configurable via ``DRIVEROS['CHURN_THRESHOLD_DAYS']``.
Declining activity is detected by comparing the driver's recent
completed trips against their own baseline over an agreed observation
window — an explainable, rule-based comparison, not a black-box score.
"""

from __future__ import annotations

import datetime as dt
from dataclasses import dataclass

from django.conf import settings
from django.db import transaction
from django.utils import timezone

from driveros.models import (
    ChurnSignal,
    ChurnSignalState,
    Driver,
    DriverLifecycleEvent,
    LifecycleEventType,
    Trip,
    TripState,
)
from driveros.services.metrics import last_qualifying_trip_date

RULE_VERSION = 'churn-rules-v1'


@dataclass
class ChurnEvaluation:
    state: str
    days_since_last_trip: int | None
    threshold_days: int
    warning_days: int
    evidence: dict


def _driveros_config() -> dict:
    return getattr(settings, 'DRIVEROS', {})


def evaluate_churn_state(
    driver: Driver, today: dt.date | None = None
) -> ChurnEvaluation:
    """Evaluate the churn lifecycle state for a driver.

    Pure evaluation: no writes. State transitions:

    - No completed trips ever -> ``churned`` is NOT assumed; the driver
      is ``healthy`` with ``days_since_last_trip=None`` (distinct case).
    - days >= threshold -> ``churned``
    - days >= threshold - warning_days -> ``approaching``
    - Recent window trips < baseline window trips * decline_ratio ->
      ``declining``
    - otherwise -> ``healthy``
    """
    cfg = _driveros_config()
    threshold = int(cfg.get('CHURN_THRESHOLD_DAYS', 14))
    warning = int(cfg.get('CHURN_WARNING_DAYS', 4))
    observation = int(cfg.get('DECLINE_OBSERVATION_DAYS', 28))

    today = today or timezone.localdate()
    last_trip = last_qualifying_trip_date(driver)

    if last_trip is None:
        # Distinct case: never completed a trip. Do not fabricate days.
        return ChurnEvaluation(
            state=ChurnSignalState.HEALTHY,
            days_since_last_trip=None,
            threshold_days=threshold,
            warning_days=warning,
            evidence={'reason': 'no_completed_trips'},
        )

    days_since = (today - last_trip).days
    evidence = {'last_trip_date': last_trip.isoformat()}

    if days_since >= threshold:
        state = ChurnSignalState.CHURNED
    elif days_since >= threshold - warning:
        state = ChurnSignalState.APPROACHING
    else:
        state = _detect_decline(driver, today, observation, evidence)

    return ChurnEvaluation(
        state=state,
        days_since_last_trip=days_since,
        threshold_days=threshold,
        warning_days=warning,
        evidence=evidence,
    )


def _detect_decline(
    driver: Driver, today: dt.date, observation_days: int, evidence: dict
) -> str:
    """Compare recent activity to the driver's own baseline.

    Recent window: the most recent ``observation_days / 2`` days.
    Baseline window: the ``observation_days / 2`` days before that.
    Declining when recent completed trips are fewer than half the
    baseline (and the baseline is non-trivial).
    """
    half = max(observation_days // 2, 1)
    recent_start = today - dt.timedelta(days=half - 1)
    baseline_end = recent_start - dt.timedelta(days=1)
    baseline_start = baseline_end - dt.timedelta(days=half - 1)

    def count(start: dt.date, end: dt.date) -> int:
        return Trip.objects.filter(
            driver=driver,
            state=TripState.COMPLETED,
            local_trip_date__gte=start,
            local_trip_date__lte=end,
        ).count()

    recent = count(recent_start, today)
    baseline = count(baseline_start, baseline_end)

    evidence.update(
        {
            'recent_window': {
                'start': recent_start.isoformat(),
                'end': today.isoformat(),
                'completed_trips': recent,
            },
            'baseline_window': {
                'start': baseline_start.isoformat(),
                'end': baseline_end.isoformat(),
                'completed_trips': baseline,
            },
        }
    )

    if baseline >= 4 and recent < baseline / 2:
        return ChurnSignalState.DECLINING
    return ChurnSignalState.HEALTHY


@transaction.atomic
def record_churn_signal(driver: Driver, evaluation: ChurnEvaluation) -> ChurnSignal:
    """Persist a churn signal and append lifecycle events on transitions.

    Idempotent per state: repeated evaluations in the same state do not
    create duplicate lifecycle events.
    """
    now = timezone.now()
    signal = ChurnSignal.objects.create(
        driver=driver,
        state=evaluation.state,
        evaluated_at=now,
        days_since_last_trip=evaluation.days_since_last_trip,
        threshold_days=evaluation.threshold_days,
        warning_days=evaluation.warning_days,
        evidence=evaluation.evidence,
        rule_version=RULE_VERSION,
    )

    previous = (
        ChurnSignal.objects.filter(driver=driver)
        .exclude(pk=signal.pk)
        .order_by('-evaluated_at')
        .first()
    )
    previous_state = previous.state if previous else None

    if evaluation.state == ChurnSignalState.CHURNED and previous_state != ChurnSignalState.CHURNED:
        DriverLifecycleEvent.objects.create(
            driver=driver,
            event_type=LifecycleEventType.CHURNED,
            occurred_at=now,
            related_signal=signal,
            trigger=f'{evaluation.days_since_last_trip} days without a completed trip',
        )
    elif evaluation.state == ChurnSignalState.DECLINING and previous_state != ChurnSignalState.DECLINING:
        DriverLifecycleEvent.objects.create(
            driver=driver,
            event_type=LifecycleEventType.DECLINE_DETECTED,
            occurred_at=now,
            related_signal=signal,
            trigger='Recent completed trips below driver baseline',
        )

    return signal


@transaction.atomic
def record_reactivation(driver: Driver, trigger: str = '') -> DriverLifecycleEvent:
    """Record a reactivation event linked to the preceding churn episode.

    The known trigger is stored as fact; unverified hypotheses must not
    be passed here (SKILL.md section 3.4).
    """
    now = timezone.now()
    last_churn = (
        ChurnSignal.objects.filter(driver=driver, state=ChurnSignalState.CHURNED)
        .order_by('-evaluated_at')
        .first()
    )
    return DriverLifecycleEvent.objects.create(
        driver=driver,
        event_type=LifecycleEventType.REACTIVATED,
        occurred_at=now,
        related_signal=last_churn,
        trigger=trigger,
    )
