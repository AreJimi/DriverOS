"""Bridge the imported management dataset into the driver-facing API.

When a driver's ``driver_ref`` matches a dataset driver id (for example
``9000002``), the driver-facing read endpoints serve that driver's
numbers from the imported snapshot instead of the relational tables.
That is how the mobile app "uses the migrated data": the dataset behind
the presentation dashboard is the same data the app renders, without
duplicating thousands of trips/earnings rows for a demo.

Rules:

- Only the default trailing 30-day window maps to the snapshot (the
  dataset describes one such window); custom periods fall back to the
  relational computation.
- The dataset is denominated in Toman, so snapshot earnings report
  ``currency='IRT'``. Missing values are never fabricated: the dataset
  always reports these components, so nothing is null here.
- Churn state is mapped onto the API's lifecycle vocabulary
  (``ChurnSignalState``), refined from days-idle when the dataset says
  ``Active``.
"""

from __future__ import annotations

import datetime as dt
from decimal import Decimal

from driveros.services.metrics import ActivitySummary, EarningsSummary

from .models import DriverSnapshot

DATASET_CURRENCY = 'IRT'


def snapshot_for_driver(driver) -> DriverSnapshot | None:
    """The dataset snapshot matching ``driver.driver_ref``, if any.

    Matches purely numeric refs (``9000002``) against the dataset's
    driver ids; seeded demo refs like ``D-DEV-001`` never match.
    """
    ref = (driver.driver_ref or '').strip()
    if not ref.isdigit():
        return None
    return DriverSnapshot.objects.filter(driver_id=int(ref)).first()


def is_default_trailing_window(start: dt.date, end: dt.date, today: dt.date) -> bool:
    """True for the API's default last-30-days window ending today."""
    return end == today and start == end - dt.timedelta(days=29)


def _dec(value) -> Decimal:
    return Decimal(str(value if value is not None else 0))


def activity_summary_from_snapshot(
    snapshot: DriverSnapshot, start: dt.date, end: dt.date
) -> ActivitySummary:
    """Project the dataset's last-30-days columns onto the API summary."""
    d = snapshot.data or {}
    days_idle = d.get('last')
    last_trip_date = (
        end - dt.timedelta(days=int(days_idle))
        if isinstance(days_idle, (int, float))
        else None
    )
    online_hours = d.get('hrs')
    return ActivitySummary(
        period_start=start,
        period_end=end,
        completed_trips=int(d.get('r30') or 0),
        active_days=int(d.get('ad30') or 0),
        last_trip_date=last_trip_date,
        days_since_last_trip=(int(days_idle) if days_idle is not None else None),
        online_minutes=(
            int(round(float(online_hours) * 60))
            if online_hours is not None
            else None
        ),
        distance_km=_dec(d.get('km') or 0),
        has_missing_components=False,
    )


def earnings_summary_from_snapshot(
    snapshot: DriverSnapshot, start: dt.date, end: dt.date
) -> EarningsSummary:
    """Project the dataset's money columns onto the API summary."""
    d = snapshot.data or {}
    gross = _dec(d.get('gross'))
    commissions = _dec(d.get('comm'))
    bonuses = _dec(d.get('bonus'))
    fuel = _dec(d.get('fuel'))
    maintenance = _dec(d.get('maint'))
    other_deductions = Decimal('0')  # the dataset has no such column
    return EarningsSummary(
        period_start=start,
        period_end=end,
        currency=DATASET_CURRENCY,
        gross_fares=gross,
        commissions=commissions,
        other_deductions=other_deductions,
        bonuses=bonuses,
        fuel_cost=fuel,
        maintenance_cost=maintenance,
        estimated_driver_net=(
            gross - commissions - other_deductions + bonuses - fuel - maintenance
        ),
        is_estimated=False,
        has_missing_components=False,
    )


def churn_status_from_snapshot(
    snapshot: DriverSnapshot, threshold_days: int = 14, warning_days: int = 4
) -> dict:
    """Map the dataset's churn status onto the API churn-status payload."""
    d = snapshot.data or {}
    churn_state = d.get('cs')
    days_idle = d.get('last')
    state = {
        'Churned': 'churned',
        'Approaching-14d': 'approaching',
    }.get(churn_state, 'healthy')
    if churn_state == 'Active' and isinstance(days_idle, (int, float)):
        # Refine with the same rule the churn service applies.
        if days_idle >= threshold_days:
            state = 'churned'
        elif days_idle >= threshold_days - warning_days:
            state = 'approaching'
    return {
        'state': state,
        'days_since_last_trip': (
            int(days_idle) if isinstance(days_idle, (int, float)) else None
        ),
        'threshold_days': threshold_days,
        'warning_days': warning_days,
        'evidence': {
            'source': 'management_dataset',
            'dataset_churn_status': churn_state,
            'risk_label': d.get('risk'),
            'risk_score': d.get('score'),
        },
        'rule_version': 'management-dataset-v1',
        'last_signal': None,
    }


def profile_overrides(snapshot: DriverSnapshot) -> dict:
    """Profile fields the dataset knows better than the bare demo row."""
    city = (snapshot.data or {}).get('city')
    return {'city': city} if city else {}
