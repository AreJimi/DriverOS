"""Shared metric definitions (SKILL.md section 9).

One authoritative backend definition per metric, reused across APIs,
the landing page, and the mobile app. Boundary rules:

- ``completed_trips``: qualifying completed trips in the selected period.
- ``active_days``: distinct local calendar days with >= 1 completed trip.
- ``last_trip_date``: latest qualifying completed-trip timestamp.
- ``days_since_last_trip``: local date difference; null when no
  qualifying trip exists (never a misleading number from a null date).
- ``estimated_driver_net``: calculated only when required components
  are available; null otherwise. Missing values are not zeros.
"""

from __future__ import annotations

import datetime as dt
from dataclasses import dataclass, field
from decimal import Decimal
from typing import Optional

from django.db.models import Max, Sum
from django.utils import timezone

from driveros.models import (
    Driver,
    DriverActivityDaily,
    EarningsRecord,
    OperatingCost,
    OperatingCostType,
    Trip,
    TripState,
)

QUALIFYING_TRIP_STATES = (TripState.COMPLETED,)


@dataclass
class ActivitySummary:
    """Activity metrics for a reporting window (local calendar days)."""

    period_start: dt.date
    period_end: dt.date
    completed_trips: int = 0
    active_days: int = 0
    last_trip_date: Optional[dt.date] = None
    days_since_last_trip: Optional[int] = None
    online_minutes: Optional[int] = None
    distance_km: Optional[Decimal] = None
    # True when any component was missing from the source data.
    has_missing_components: bool = field(default=False)


def _qualifying_trips(driver: Driver, start: dt.date, end: dt.date):
    """Completed trips whose local trip date falls in [start, end]."""
    return Trip.objects.filter(
        driver=driver,
        state__in=QUALIFYING_TRIP_STATES,
        local_trip_date__gte=start,
        local_trip_date__lte=end,
    )


def last_qualifying_trip_date(driver: Driver) -> Optional[dt.date]:
    """Latest local date with a qualifying completed trip, or None."""
    latest = Trip.objects.filter(
        driver=driver, state__in=QUALIFYING_TRIP_STATES
    ).aggregate(d=Max('local_trip_date'))['d']
    return latest


def days_since_last_trip(driver: Driver, today: Optional[dt.date] = None) -> Optional[int]:
    """Local date difference from the last completed trip.

    Returns None when the driver has no completed trips; a missing
    value is not zero (SKILL.md sections 3.2, 9).
    """
    last = last_qualifying_trip_date(driver)
    if last is None:
        return None
    today = today or timezone.localdate()
    return (today - last).days


def activity_summary(driver: Driver, start: dt.date, end: dt.date) -> ActivitySummary:
    """Compute the activity summary for a local-date window."""
    trips = _qualifying_trips(driver, start, end)
    completed_trips = trips.count()

    daily_rows = DriverActivityDaily.objects.filter(
        driver=driver, activity_date__gte=start, activity_date__lte=end
    )
    active_days = daily_rows.filter(completed_trips__gte=1).values(
        'activity_date'
    ).distinct().count()

    # Fall back to trips when daily aggregates are absent, so the
    # summary remains correct before aggregation jobs have run.
    if not daily_rows.exists() and completed_trips:
        active_days = trips.values('local_trip_date').distinct().count()

    online_minutes_agg = daily_rows.aggregate(v=Sum('online_minutes'))['v']
    distance_agg = daily_rows.aggregate(v=Sum('distance_km'))['v']

    last_trip = last_qualifying_trip_date(driver)
    days_since = None
    if last_trip is not None:
        days_since = (end - last_trip).days if last_trip > end else (timezone.localdate() - last_trip).days

    return ActivitySummary(
        period_start=start,
        period_end=end,
        completed_trips=completed_trips,
        active_days=active_days,
        last_trip_date=last_trip,
        days_since_last_trip=days_since,
        online_minutes=online_minutes_agg,
        distance_km=distance_agg,
        has_missing_components=(
            daily_rows.exists()
            and (online_minutes_agg is None or distance_agg is None)
        ),
    )


@dataclass
class EarningsSummary:
    """Monetary summary for a period (SKILL.md sections 3.5, 9)."""

    period_start: dt.date
    period_end: dt.date
    currency: str
    gross_fares: Optional[Decimal] = None
    commissions: Optional[Decimal] = None
    other_deductions: Optional[Decimal] = None
    bonuses: Optional[Decimal] = None
    fuel_cost: Optional[Decimal] = None
    maintenance_cost: Optional[Decimal] = None
    estimated_driver_net: Optional[Decimal] = None
    is_estimated: bool = False
    has_missing_components: bool = False


def earnings_summary(
    driver: Driver, start: dt.date, end: dt.date, currency: str = 'IRR'
) -> EarningsSummary:
    """Compute earnings and estimated net for a period.

    ``estimated_driver_net = gross_fares - commissions -
    other_deductions + bonuses - fuel_cost - maintenance_cost``

    Only calculated when every required component is available. Null
    components mean "not reported", never zero.
    """
    earnings = (
        EarningsRecord.objects.filter(
            driver=driver,
            currency=currency,
            period_start__lte=end,
            period_end__gte=start,
        )
        .order_by('period_start')
        .first()
    )
    costs = OperatingCost.objects.filter(
        driver=driver,
        currency=currency,
        period_start__lte=end,
        period_end__gte=start,
    )
    fuel = costs.filter(cost_type=OperatingCostType.FUEL).aggregate(
        v=Sum('amount')
    )['v']
    maintenance = costs.filter(
        cost_type=OperatingCostType.MAINTENANCE
    ).aggregate(v=Sum('amount'))['v']

    summary = EarningsSummary(
        period_start=start,
        period_end=end,
        currency=currency,
        gross_fares=getattr(earnings, 'gross_fares', None),
        commissions=getattr(earnings, 'commissions', None),
        other_deductions=getattr(earnings, 'other_deductions', None),
        bonuses=getattr(earnings, 'bonuses', None),
        fuel_cost=fuel,
        maintenance_cost=maintenance,
        is_estimated=bool(earnings and earnings.is_estimated),
    )

    components = [
        summary.gross_fares,
        summary.commissions,
        summary.other_deductions,
        summary.bonuses,
        summary.fuel_cost,
        summary.maintenance_cost,
    ]
    summary.has_missing_components = any(c is None for c in components)

    if not summary.has_missing_components:
        summary.estimated_driver_net = (
            summary.gross_fares
            - summary.commissions
            - summary.other_deductions
            + summary.bonuses
            - summary.fuel_cost
            - summary.maintenance_cost
        )
    return summary
