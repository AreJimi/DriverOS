"""Feature engineering for the churn model (SKILL.md sections 6.1, 6.2).

Features follow the repository's feature-engineering report
(``reports/Snapp_Driver_Feature_Engineering_FA_clean_Churn Prediction
Dataset.md``): only variables available *before* the prediction moment.
The dataset's ``score``/``risk`` (simulated model output), ``last``/
``to14`` (recency at snapshot time), and campaign outcome fields
(``fun``, ``cost``, ``pay``, ``recv``) are deliberately excluded — the
report flags them as leakage when used as model inputs.

Target: ``1`` when the driver churned (14+ days without a completed
trip), ``0`` otherwise. Blocked accounts are excluded: blocking is an
account decision, not behavioral churn (report section 6.3).
"""

from __future__ import annotations

import math

SEGMENT_COLUMNS = (
    'seg_full_time', 'seg_part_time', 'seg_irregular',
    'seg_low_activity', 'seg_new',
)

NUMERIC_FEATURES = (
    'rides_last_30', 'rides_prev_30', 'rides_delta', 'rides_change_pct',
    'active_days_last_30', 'active_days_prev_30', 'active_days_delta',
    'rides_per_active_day', 'tenure_days', 'past_churn_episodes',
    'avg_fare', 'gross_income', 'commission', 'commission_share',
    'bonus_share', 'fuel_cost', 'maintenance_cost', 'operating_cost_ratio',
    'net_income', 'net_margin', 'toman_per_online_hour', 'online_hours',
    'distance_km', 'incentive_failures', 'data_stale_days',
)


def _num(value) -> float:
    """Best-effort float coercion; missing values are 0, not fabricated."""
    try:
        number = float(value)
    except (TypeError, ValueError):
        return 0.0
    if math.isnan(number) or math.isinf(number):
        return 0.0
    return number


def driver_label(d: dict) -> int | None:
    """1 = churned, 0 = retained. ``None`` for excluded rows."""
    if str(d.get('st') or '') == 'Blocked':
        return None
    if d.get('cs') == 'Churned':
        return 1
    if d.get('cs') == 'Active' and isinstance(d.get('last'), (int, float)) \
            and d['last'] >= 14:
        return 1
    return 0


def build_feature_row(d: dict) -> tuple[str, ...] | None:
    """Named feature values for one driver document, or ``None``.

    Returns ``(segment_value, *numeric_values)`` where ``segment_value``
    is one of the ``SEGMENT_ONE_HOT`` keys.
    """
    label = driver_label(d)
    if label is None:
        return None

    rides = _num(d.get('r30'))
    rides_prev = _num(d.get('rp30'))
    active_days = _num(d.get('ad30'))
    active_days_prev = _num(d.get('adp30'))
    gross = _num(d.get('gross'))
    fuel = _num(d.get('fuel'))
    maint = _num(d.get('maint'))
    net = _num(d.get('net'))
    comm = _num(d.get('comm'))
    bonus = _num(d.get('bonus'))

    values = {
        'rides_last_30': rides,
        'rides_prev_30': rides_prev,
        'rides_delta': rides - rides_prev,
        'rides_change_pct': (
            (rides - rides_prev) / rides_prev * 100 if rides_prev > 0 else 0.0
        ),
        'active_days_last_30': active_days,
        'active_days_prev_30': active_days_prev,
        'active_days_delta': active_days - active_days_prev,
        'rides_per_active_day': rides / active_days if active_days > 0 else 0.0,
        'tenure_days': _num(d.get('ten')),
        'past_churn_episodes': _num(d.get('ep')),
        'avg_fare': _num(d.get('fare')),
        'gross_income': gross,
        'commission': comm,
        'commission_share': comm / gross if gross > 0 else 0.0,
        'bonus_share': bonus / gross if gross > 0 else 0.0,
        'fuel_cost': fuel,
        'maintenance_cost': maint,
        'operating_cost_ratio': (fuel + maint) / gross if gross > 0 else 0.0,
        'net_income': net,
        'net_margin': net / gross if gross > 0 else 0.0,
        'toman_per_online_hour': _num(d.get('eph')),
        'online_hours': _num(d.get('hrs')),
        'distance_km': _num(d.get('km')),
        'incentive_failures': _num(d.get('ifail')),
        'data_stale_days': _num(d.get('upd')),
    }
    return segment_key(d), tuple(values[name] for name in NUMERIC_FEATURES)


SEGMENT_ONE_HOT = {
    'Full-time': 'seg_full_time',
    'Part-time': 'seg_part_time',
    'Irregular': 'seg_irregular',
    'Low-activity': 'seg_low_activity',
    'New': 'seg_new',
}


def segment_key(d: dict) -> str:
    """Behavioral segment, mapped onto the one-hot columns."""
    return SEGMENT_ONE_HOT.get(str(d.get('seg') or ''), '')


def feature_names() -> list[str]:
    """Full ordered feature list: one-hot segment + numeric block."""
    return list(SEGMENT_COLUMNS) + list(NUMERIC_FEATURES)


def row_to_vector(segment_value: str, numeric_values) -> list[float]:
    """One-hot segment flags followed by the numeric values."""
    return [
        1.0 if segment_value == column else 0.0
        for column in SEGMENT_COLUMNS
    ] + [float(v) for v in numeric_values]


def build_dataset(documents: list[dict]) -> dict:
    """Feature matrix + labels + ids from driver snapshot documents."""
    rows: list[tuple[int, list[float]]] = []
    for doc in documents:
        built = build_feature_row(doc)
        if built is None:
            continue
        segment_value, numeric_values = built
        label = driver_label(doc)
        rows.append((label, row_to_vector(segment_value, numeric_values)))
    labels = [label for label, _ in rows]
    matrix = [vector for _, vector in rows]
    return {
        'labels': labels,
        'matrix': matrix,
        'positives': sum(labels),
        'total': len(labels),
    }
