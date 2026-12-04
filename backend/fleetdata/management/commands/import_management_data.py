"""Import the DriverOS management dataset (xlsx) into DriverSnapshot rows.

Reads every sheet of ``presentation/data/DriverOS_Full_Dataset.xlsx`` and
stores one JSON document per driver, mirroring the compact field names
the presentation dashboard uses (``data.js``). Re-running the command
updates the existing rows in place (upsert by driver id).

Usage::

    python manage.py import_management_data
    python manage.py import_management_data --file /path/to/other.xlsx --prune
"""

from __future__ import annotations

import ast
import datetime as dt
import json
from pathlib import Path

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone

import openpyxl

from driveros.models import Driver
from fleetdata.models import DriverSnapshot

# Journey rows belong to one driver in row order (the sheet has no driver
# id column): 8 consecutive rows per driver, in Drivers_Extended order.
JOURNEY_SHEET = 'Journey_Timeline'
WEEKS_PER_DRIVER = 8

# Per-driver sheets keyed by the sheet name and its driver-id column.
ID_COLUMNS = {
    'Pain_Point_Log': 'Driver_ID',
    'Churn_Reasons': 'Driver_ID',
    'Support_Tickets': 'Driver_ID',
    'Incentive_Feedback': 'Driver_ID',
    'Reactivation_Events': 'Driver_ID',
    'Driver_Case_Studies': 'Driver_ID',
}

NULLISH = {'', 'null', 'none', 'n/a', 'na', '-'}

# Dataset labels -> the Driver model's status vocabularies. The shells
# are identity rows only (city/status); all metrics stay in snapshots.
_ACCOUNT_STATUS = {'Blocked': 'suspended', 'Active': 'active'}
_ACTIVITY_STATUS = {
    'Churned': 'churned',
    'Approaching-14d': 'declining',
    'Active': 'active',
}


def driver_shell_defaults(doc):
    """Driver-row fields projected from a dataset document."""
    activated = None
    join = doc.get('join')
    if join:
        try:
            activated = timezone.make_aware(dt.datetime.fromisoformat(str(join)))
        except (ValueError, TypeError):
            activated = None
    return {
        'city': doc.get('city') or 'Tehran',
        'account_status': _ACCOUNT_STATUS.get(doc.get('st'), 'active'),
        'activity_status': _ACTIVITY_STATUS.get(doc.get('cs'), 'active'),
        'activated_at': activated,
        'source_ids': {'management_dataset': doc.get('id')},
    }


def _clean(value):
    """Normalize a cell: strip strings, map null-ish text to None."""
    if value is None:
        return None
    if isinstance(value, str):
        s = value.strip()
        return None if s.lower() in NULLISH else s
    if isinstance(value, float) and value.is_integer():
        return int(value)
    return value


def _num(value, default=0):
    v = _clean(value)
    if v is None:
        return default
    try:
        f = float(v)
    except (TypeError, ValueError):
        return default
    return int(f) if f.is_integer() else f


def _str(value, default=''):
    v = _clean(value)
    return v if isinstance(v, str) else (default if v is None else str(v))


def _parse_collection(value):
    """Parse a Python-literal / JSON string cell into a list."""
    v = _clean(value)
    if v is None:
        return []
    if isinstance(v, (list, tuple)):
        return [_clean(x) for x in v]
    if isinstance(v, dict):
        return [v]
    text = str(v)
    for parser in (ast.literal_eval, json.loads):
        try:
            parsed = parser(text)
        except (ValueError, SyntaxError, TypeError):
            continue
        if parsed is None:
            return []
        if isinstance(parsed, (list, tuple)):
            return [_clean(x) for x in parsed]
        if isinstance(parsed, dict):
            return [parsed]
        return [parsed]
    return [text]


def _rows(sheet):
    """Yield dicts keyed by header name for every data row of a sheet."""
    it = sheet.iter_rows(values_only=True)
    try:
        header = [str(h).strip() if h is not None else '' for h in next(it)]
    except StopIteration:
        return
    for row in it:
        if all(v is None for v in row):
            continue
        yield {h: v for h, v in zip(header, row) if h}


def _journey_groups(sheet):
    """Split Journey_Timeline into consecutive per-driver blocks of 8 rows.

    A new block starts whenever the week counter resets to its first week.
    """
    groups, current, first_week = [], [], None
    for row in _rows(sheet):
        week = _num(row.get('Week'), -1)
        if first_week is None:
            first_week = week
        if current and week == first_week:
            groups.append(current)
            current = []
        current.append(row)
    if current:
        groups.append(current)
    return groups


class Command(BaseCommand):
    help = 'Import the DriverOS management dataset (xlsx) into DriverSnapshot rows.'

    def add_arguments(self, parser):
        default = (
            Path(settings.BASE_DIR).parent
            / 'presentation'
            / 'data'
            / 'DriverOS_Full_Dataset.xlsx'
        )
        parser.add_argument('--file', default=str(default), help='Path to the xlsx dataset.')
        parser.add_argument(
            '--prune', action='store_true',
            help='Delete snapshots whose driver id is absent from the file.',
        )

    @transaction.atomic
    def handle(self, *args, **options):
        path = Path(options['file'])
        if not path.exists():
            raise CommandError(f'Dataset file not found: {path}')

        wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
        self.stdout.write(f'Reading {path.name} (sheets: {", ".join(wb.sheetnames)})')

        if 'Drivers_Extended' not in wb.sheetnames:
            raise CommandError("The dataset has no 'Drivers_Extended' sheet.")
        driver_rows = list(_rows(wb['Drivers_Extended']))
        if not driver_rows:
            raise CommandError('Drivers_Extended has no data rows.')

        journeys = _journey_groups(wb[JOURNEY_SHEET]) if JOURNEY_SHEET in wb.sheetnames else []
        per_driver = {
            name: self._group_by_id(_rows(wb[name]), col)
            for name, col in ID_COLUMNS.items()
            if name in wb.sheetnames
        }

        docs = {}
        for i, row in enumerate(driver_rows):
            driver_id = _num(row.get('Driver_ID') or row.get('ID'), 0)
            if not driver_id:
                self.stderr.write(f'Skipping Drivers_Extended row {i + 2}: missing Driver_ID.')
                continue
            docs[driver_id] = self._build_document(i, row, journeys, per_driver)

        if not docs:
            raise CommandError('No usable driver rows were found in the file.')

        existing = set(DriverSnapshot.objects.values_list('driver_id', flat=True))
        to_create = [
            DriverSnapshot(driver_id=k, data=v, source_file=path.name)
            for k, v in docs.items() if k not in existing
        ]
        to_update = [k for k in docs if k in existing]
        DriverSnapshot.objects.bulk_create(to_create, batch_size=200)
        for k in to_update:
            snapshot = DriverSnapshot.objects.get(driver_id=k)
            snapshot.data = docs[k]
            snapshot.source_file = path.name
            snapshot.save(update_fields=['data', 'source_file', 'imported_at'])

        if options['prune']:
            stale = list(existing - set(docs))
            if stale:
                deleted, _ = DriverSnapshot.objects.filter(driver_id__in=stale).delete()
                self.stdout.write(f'Pruned {deleted} stale snapshot(s).')
            # Stale identity shells: only when no snapshot remains and
            # no login user is linked (never drop a usable account).
            removed, _ = Driver.objects.filter(
                driver_ref__in=[str(k) for k in stale], user__isnull=True,
            ).delete()
            if removed:
                self.stdout.write(f'Pruned {removed} stale driver shell(s).')

        shells_created, shells_updated = self._materialize_driver_shells(docs)
        self.stdout.write(
            f'Driver shells: {shells_created} created, {shells_updated} updated.'
        )

        self.stdout.write(self.style.SUCCESS(
            f'Imported {len(docs)} drivers '
            f'({len(to_create)} created, {len(to_update)} updated) from {path.name}.'
        ))

    def _materialize_driver_shells(self, docs):
        """Create/update a Driver identity row per dataset driver.

        The shells let staff tooling address every dataset driver (the
        mobile inspection picker, ``?driver_ref=`` reads, and optional
        logins via ``create_driver_login``), while all metrics keep
        coming from the snapshots through ``fleetdata.services``.
        Existing rows are updated in place; a linked ``user`` is never
        touched.
        """
        refs = [str(k) for k in docs]
        existing = {
            d.driver_ref: d
            for d in Driver.objects.filter(driver_ref__in=refs)
        }
        to_create, to_update = [], []
        for driver_id, doc in docs.items():
            ref = str(driver_id)
            defaults = driver_shell_defaults(doc)
            shell = existing.get(ref)
            if shell is None:
                to_create.append(Driver(driver_ref=ref, **defaults))
                continue
            changed = False
            for field, value in defaults.items():
                if getattr(shell, field, None) != value:
                    setattr(shell, field, value)
                    changed = True
            if changed:
                to_update.append(shell)
        Driver.objects.bulk_create(to_create, batch_size=200)
        if to_update:
            Driver.objects.bulk_update(
                to_update,
                ['city', 'account_status', 'activity_status', 'activated_at', 'source_ids'],
            )
        return len(to_create), len(to_update)

    # -- helpers ---------------------------------------------------------------

    def _group_by_id(self, rows, id_column):
        groups = {}
        for row in rows:
            driver_id = _num(row.get(id_column), 0)
            if driver_id:
                groups.setdefault(driver_id, []).append(row)
        return groups

    def _build_document(self, index, row, journeys, per_driver):
        """Map one Drivers_Extended row onto the dashboard's compact document."""
        driver_id = _num(row.get('Driver_ID'), 0)

        # Journey rows are matched by row order, like the dashboard does.
        chunk = journeys[index] if index < len(journeys) else [][:WEEKS_PER_DRIVER]
        chunk = chunk[:WEEKS_PER_DRIVER]
        wk = [_num(r.get('Weekly_Rides')) for r in chunk]
        wst = [_str(r.get('Journey_Stage'), 'Normal') for r in chunk]

        pains = [
            [_str(p.get('Pain_Type')), _str(p.get('Severity'), 'medium'),
             _str(p.get('Source'), 'survey'), (_str(p.get('Reported_Date')) or '')[:10]]
            for p in per_driver.get('Pain_Point_Log', {}).get(driver_id, [])
            if _str(p.get('Pain_Type'))
        ]
        reasons = [
            [_str(w.get('Reason')), _str(w.get('Evidence_Type'), 'inferred')]
            for w in per_driver.get('Churn_Reasons', {}).get(driver_id, [])
            if _str(w.get('Reason'))
        ]
        tickets = [
            [_str(t.get('Contact_Reason')), (_str(t.get('Created_At')) or '')[:10],
             _str(t.get('Outcome'), 'open'), _num(t.get('Repeat_Count'), 0)]
            for t in per_driver.get('Support_Tickets', {}).get(driver_id, [])
            if _str(t.get('Contact_Reason'))
        ]
        reactivations = [
            [_num(r.get('Break_Length_Days')), _str(r.get('Trigger'), 'unknown'),
             _str(r.get('Success'), 'No')]
            for r in per_driver.get('Reactivation_Events', {}).get(driver_id, [])
        ]

        feedback = per_driver.get('Incentive_Feedback', {}).get(driver_id, [])[-1:] \
            if per_driver.get('Incentive_Feedback') else []
        preferred = _clean(feedback[0].get('Preferred_Reward_Type')) if feedback else None
        feasibility = _num(feedback[0].get('Target_Feasibility_Score'), 0) if feedback else 0
        best_time = _str(feedback[0].get('Timing_Preference')) if feedback else ''

        cases = per_driver.get('Driver_Case_Studies', {}).get(driver_id, [])
        quote = _str(cases[-1].get('Anonymized_Quote')) if cases else ''

        return {
            'id': driver_id,
            'city': _str(row.get('City')),
            'st': _str(row.get('Account_Status'), 'Active'),
            'seg': _str(row.get('Segment_Rule_Recalculated')),
            'aseg': _str(row.get('Activity_Segment')),
            'join': _str(row.get('Join_Date')) or None,
            'ten': _num(row.get('Tenure_Days')),
            'r30': _num(row.get('Rides_Last_30')),
            'rp30': _num(row.get('Rides_Previous_30')),
            'ad30': _num(row.get('Active_Days_Last_30')),
            'adp30': _num(row.get('Active_Days_Previous_30')),
            'last': _num(row.get('Last_Trip_Days_Ago')),
            'to14': _num(row.get('Days_To_14d_Threshold')),
            'cs': _str(row.get('Churn_Status'), 'Active'),
            'ep': _num(row.get('Churn_Episode_Count')),
            'score': _num(row.get('Churn_Risk_Score')),
            'risk': _str(row.get('Churn_Risk_Level')),
            'chg': _num(row.get('Rides_Change_Percent')),
            'fare': _num(row.get('Avg_Fare_Toman')),
            'gross': _num(row.get('Gross_Income_30d_Toman')),
            'rate': _num(row.get('Commission_Rate')),
            'comm': _num(row.get('Commission_30d_Toman')),
            'bonus': _num(row.get('Bonus_Income_30d_Toman')),
            'fuel': _num(row.get('Fuel_Cost_30d_Toman')),
            'maint': _num(row.get('Maintenance_Cost_30d_Toman')),
            'net': _num(row.get('Estimated_Net_Income_30d_Toman')),
            'hrs': _num(row.get('Online_Hours_30d')),
            'eph': _num(row.get('Earnings_Per_Hour_Toman')),
            'km': _num(row.get('Total_Distance_30d_Km')),
            'camp': _str(row.get('Campaign_Type')),
            't1': _num(row.get('Incentive_Trip_Target_1')),
            'w1': _num(row.get('Incentive_Reward_1_Toman')),
            't2': _num(row.get('Incentive_Trip_Target_2')),
            'w2': _num(row.get('Incentive_Reward_2_Toman')),
            'pay': _num(row.get('Incentive_Payment_Amount_Toman')),
            'recv': _num(row.get('Incentive_Reward_Received_Toman')),
            'cost': _num(row.get('Cost_To_Snapp_Toman')),
            'fun': _str(row.get('Funnel_Stage'), 'NotViewed'),
            'skip': _clean(row.get('Skip_Reason')),
            'ifail': _num(row.get('Incentive_Failed')),
            'dl': _num(row.get('Incentive_Deadline_Days'), 14),
            'dq': _str(row.get('Data_Quality'), 'Good'),
            'miss': _clean(row.get('Missing_Fields')),
            'src': _str(row.get('Data_Source'), 'payments_db'),
            'upd': _num(row.get('Data_Last_Updated_Days_Ago')),
            'rec': _str(row.get('Recommended_Action'), 'No immediate action'),
            'hist': _parse_collection(row.get('Partnership_History')),
            'wk': wk,
            'wst': wst,
            'pain': pains,
            'why': reasons,
            'tix': tickets,
            'pref': preferred,
            'feas': feasibility,
            'time': best_time,
            'react': reactivations[-1] if reactivations else None,
            'quote': quote or None,
        }
