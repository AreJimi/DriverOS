"""Behavioral segment assignment (SKILL.md section 3.3).

Segments: full_time, part_time, newly_active, irregular. Rules are
configurable and versioned via :class:`~driveros.models.SegmentRule`;
thresholds are never hard-coded into product logic. Each assignment
records the rule/version, effective date, evidence, and confidence.
"""

from __future__ import annotations

import datetime as dt

from django.db import transaction
from django.utils import timezone

from driveros.models import (
    Driver,
    DriverActivityDaily,
    DriverSegmentAssignment,
    SegmentName,
    SegmentRule,
)
from driveros.services.metrics import last_qualifying_trip_date

RULE_VERSION_PREFIX = 'segment-rules'

# Default rule parameters; overridable per SegmentRule row.
DEFAULT_PARAMETERS = {
    SegmentName.FULL_TIME: {'min_active_days': 15, 'window_days': 30},
    SegmentName.PART_TIME: {'min_active_days': 5, 'max_active_days': 14, 'window_days': 30},
    SegmentName.NEWLY_ACTIVE: {'min_days_since_activation': 0, 'max_days_since_activation': 30},
    SegmentName.IRREGULAR: {'max_active_days': 4, 'window_days': 30},
}


def get_active_rule(segment: str) -> SegmentRule:
    """Return the active rule for a segment, creating the default if absent."""
    rule = SegmentRule.objects.filter(name=segment, is_active=True).order_by('-version').first()
    if rule is None:
        rule = SegmentRule.objects.create(
            name=segment,
            version=1,
            parameters=DEFAULT_PARAMETERS.get(segment, {}),
            is_active=True,
        )
    return rule


def _active_days(driver: Driver, start: dt.date, end: dt.date) -> int:
    rows = DriverActivityDaily.objects.filter(
        driver=driver, activity_date__gte=start, activity_date__lte=end
    )
    if rows.exists():
        return rows.filter(completed_trips__gte=1).values('activity_date').distinct().count()
    # Fall back to trips before aggregation has run.
    from driveros.models import Trip, TripState

    return (
        Trip.objects.filter(
            driver=driver,
            state=TripState.COMPLETED,
            local_trip_date__gte=start,
            local_trip_date__lte=end,
        )
        .values('local_trip_date')
        .distinct()
        .count()
    )


def evaluate_segment(driver: Driver, today: dt.date | None = None) -> tuple[str, dict, dict]:
    """Evaluate the primary segment for a driver.

    Returns ``(segment, evidence, parameters)``. Evaluation order:
    newly_active (tenure-based) first, then activity-density rules.
    """
    today = today or timezone.localdate()
    evidence: dict = {'evaluation_date': today.isoformat()}

    # Newly active: activated within the configured window.
    newly_rule = get_active_rule(SegmentName.NEWLY_ACTIVE)
    newly_params = newly_rule.parameters or DEFAULT_PARAMETERS[SegmentName.NEWLY_ACTIVE]
    if driver.activated_at is not None:
        activation_date = timezone.localdate(driver.activated_at)
        tenure_days = (today - activation_date).days
        evidence['tenure_days'] = tenure_days
        if 0 <= tenure_days <= int(newly_params.get('max_days_since_activation', 30)):
            return SegmentName.NEWLY_ACTIVE, evidence, newly_params

    # Activity-density segments over the configured window.
    full_rule = get_active_rule(SegmentName.FULL_TIME)
    full_params = full_rule.parameters or DEFAULT_PARAMETERS[SegmentName.FULL_TIME]
    window = int(full_params.get('window_days', 30))
    start = today - dt.timedelta(days=window - 1)
    active_days = _active_days(driver, start, today)
    evidence['window_days'] = window
    evidence['active_days'] = active_days

    if active_days >= int(full_params.get('min_active_days', 15)):
        return SegmentName.FULL_TIME, evidence, full_params

    part_rule = get_active_rule(SegmentName.PART_TIME)
    part_params = part_rule.parameters or DEFAULT_PARAMETERS[SegmentName.PART_TIME]
    if active_days >= int(part_params.get('min_active_days', 5)):
        return SegmentName.PART_TIME, evidence, part_params

    irregular_rule = get_active_rule(SegmentName.IRREGULAR)
    irregular_params = irregular_rule.parameters or DEFAULT_PARAMETERS[SegmentName.IRREGULAR]
    return SegmentName.IRREGULAR, evidence, irregular_params


@transaction.atomic
def assign_segment(driver: Driver, today: dt.date | None = None) -> DriverSegmentAssignment:
    """Evaluate and persist today's segment assignment (idempotent per day)."""
    today = today or timezone.localdate()
    existing = DriverSegmentAssignment.objects.filter(
        driver=driver, effective_date=today
    ).first()
    if existing:
        return existing

    segment, evidence, params = evaluate_segment(driver, today)
    rule = get_active_rule(segment)
    return DriverSegmentAssignment.objects.create(
        driver=driver,
        segment=segment,
        rule=rule,
        effective_date=today,
        evaluated_at=timezone.now(),
        evidence={**evidence, 'rule_parameters': params},
    )
