"""Seed realistic demo data for the dev driver (D-DEV-001).

Idempotent: wipes this driver's trips/activity/earnings/costs/offers/
recommendations, then regenerates a coherent 120-day history so the
driver app has real data to render.
"""

from __future__ import annotations

import datetime as dt
import random

from decimal import Decimal

from django.core.management.base import BaseCommand
from django.utils import timezone

from driveros.models import (
    AIRecommendation,
    DataSource,
    Driver,
    DriverActivityDaily,
    DriverOffer,
    EarningsRecord,
    Incentive,
    OperatingCost,
    Trip,
)

RNG = random.Random(20261203)

INCENTIVES = [
    {
        'code': 'surge-thursday-tehran',
        'title': 'پاداش پنجشنبه‌های پرتردد',
        'description': 'اگر در ۱۴ روز آینده ۴۰ سفر تکمیل‌شده ثبت کنی، ۴۵۰,۰۰۰,۰۰۰ ریال پاداش می‌گیری.',
        'target_metric': 'completed_trips',
        'target_value': '40',
        'window': 14,
        'offer_status': 'accepted',
        'payout_cap': '450000000',
    },
    {
        'code': 'morning-peak-tehran',
        'title': 'چالش سفرهای اوج صبح',
        'description': 'طی ۷ روز آینده ۲۵ سفر در ساعات اوج (۷ تا ۹ صبح) تکمیل کن و ۲۰۰,۰۰۰,۰۰۰ ریال جایزه بگیر.',
        'target_metric': 'completed_trips',
        'target_value': '25',
        'window': 7,
        'offer_status': 'viewed',
        'payout_cap': '200000000',
    },
    {
        'code': 'weekend-warrior-tehran',
        'title': 'پاداش آخر هفته',
        'description': 'در ۱۰ روز آینده ۳۰ سفر تکمیل کن تا ۳۰۰,۰۰۰,۰۰۰ ریال پاداش بگیری.',
        'target_metric': 'completed_trips',
        'target_value': '30',
        'window': 10,
        'offer_status': 'sent',
        'payout_cap': '300000000',
    },
]

RECOMMENDATIONS = [
    {
        'recommendation_type': 'daily_action',
        'action': 'امروز در بازه ۱۷ تا ۱۹ آنلاین بمان تا شانس سفرهای اوج را بالا ببری.',
        'expected_benefit': 'تا ۱۸٪ درآمد بیشتر نسبت به میانگین روزهای معمولی',
        'confidence': '0.82',
    },
    {
        'recommendation_type': 'growth_plan',
        'action': 'با ادامه سفرهای ثابت، سطح وفاداریت تا پایان ماه یک سطح بالا می‌رود.',
        'expected_benefit': 'اولویت در سرویس‌های حاشیه‌ای و پشتیبانی سریع‌تر',
        'confidence': '0.74',
    },
    {
        'recommendation_type': 'incentive_suggestion',
        'action': 'به چالش «سفرهای اوج صبح» بپیوند؛ دیشب به هدفت نزدیک شدی.',
        'expected_benefit': 'تا ۲۰۰,۰۰۰,۰۰۰ ریال پاداش تکمیلی',
        'confidence': '0.69',
    },
]


class Command(BaseCommand):
    help = 'Seed realistic demo data for D-DEV-001 (idempotent).'

    def add_arguments(self, parser):
        parser.add_argument('--days', type=int, default=120)

    def handle(self, *args, **options):
        days = options['days']
        driver = Driver.objects.get(driver_ref='D-DEV-001')
        source, _ = DataSource.objects.get_or_create(
            key='demo-seed',
            defaults={'name': 'Demo seed data', 'owner': 'DriverOS'},
        )

        driver.activity_daily.all().delete()
        driver.trips.all().delete()
        driver.earnings_records.all().delete()
        driver.operating_costs.all().delete()
        driver.recommendations.all().delete()
        DriverOffer.objects.filter(driver=driver).delete()

        today = timezone.localdate()
        start = today - dt.timedelta(days=days - 1)
        self._seed_activity(driver, source, start, today)
        self._seed_earnings(driver, source, start, today)
        self._seed_costs(driver, source, today)
        self._seed_incentives(driver, today)
        self._seed_recommendations(driver)

        self.stdout.write(
            self.style.SUCCESS(
                'Seeded %s: %d activity days, %d trips'
                % (
                    driver.driver_ref,
                    driver.activity_daily.count(),
                    driver.trips.count(),
                )
            )
        )

    # -- activity & trips -------------------------------------------------

    def _seed_activity(self, driver, source, start, today):
        source_trip_seq = 0
        for offset in range((today - start).days + 1):
            day = start + dt.timedelta(days=offset)
            # Fridays mostly off.
            if day.weekday() == 4 and RNG.random() < 0.85:
                continue
            if RNG.random() < 0.08:  # rest day
                continue
            completed = RNG.randint(3, 14)
            if day == today:
                completed = min(completed, 6)
            DriverActivityDaily.objects.create(
                driver=driver,
                activity_date=day,
                completed_trips=completed,
                online_minutes=completed * RNG.randint(18, 26),
                distance_km=Decimal(completed * RNG.randint(9, 14)),
                source=source,
            )
            for _ in range(completed):
                source_trip_seq += 1
                cancelled = RNG.random() < 0.07
                Trip.objects.create(
                    driver=driver,
                    source_trip_id=f'seed-{day.isoformat()}-{source_trip_seq}',
                    state='cancelled' if cancelled else 'completed',
                    local_trip_date=day,
                    completed_at=dt.datetime.combine(
                        day,
                        dt.time(RNG.randint(6, 23), RNG.randint(0, 59)),
                        tzinfo=dt.timezone.utc,
                    )
                    if not cancelled
                    else None,
                    distance_km=Decimal(RNG.randint(2, 24))
                    + Decimal(RNG.randint(0, 9)) / 10,
                    duration_minutes=RNG.randint(8, 45),
                    source=source,
                )

    # -- earnings & costs --------------------------------------------------

    def _seed_earnings(self, driver, source, start, today):
        first_of_month = today.replace(day=1)
        prev_start = (first_of_month - dt.timedelta(days=1)).replace(day=1)
        prev_end = first_of_month - dt.timedelta(days=1)
        prev_prev_start = (prev_start - dt.timedelta(days=1)).replace(day=1)
        prev_prev_end = prev_start - dt.timedelta(days=1)
        for month_start, month_end in [
            (prev_prev_start, prev_prev_end),
            (prev_start, prev_end),
            (first_of_month, today),
        ]:
            if month_end >= start:
                self._upsert_month(driver, source, month_start, month_end)

    def _upsert_month(self, driver, source, month_start, month_end):
        activity = DriverActivityDaily.objects.filter(
            driver=driver,
            activity_date__gte=month_start,
            activity_date__lte=month_end,
        )
        trips = sum(d.completed_trips for d in activity)
        gross = Decimal(trips) * Decimal(1_200_000)
        commissions = (gross * Decimal('0.20')).quantize(Decimal('1'))
        other = (gross * Decimal('0.02')).quantize(Decimal('1'))
        bonuses = Decimal(RNG.randint(10, 35)) * Decimal(1_000_000)
        EarningsRecord.objects.update_or_create(
            driver=driver,
            period_start=month_start,
            period_end=month_end,
            currency='IRR',
            defaults={
                'gross_fares': gross,
                'commissions': commissions,
                'other_deductions': other,
                'bonuses': bonuses,
                'is_estimated': False,
                'source': source,
            },
        )

    def _seed_costs(self, driver, source, today):
        first_of_month = today.replace(day=1)
        prev_start = (first_of_month - dt.timedelta(days=1)).replace(day=1)
        for month_start, month_end in [
            (prev_start, first_of_month - dt.timedelta(days=1)),
            (first_of_month, today),
        ]:
            OperatingCost.objects.create(
                driver=driver,
                cost_type='fuel',
                period_start=month_start,
                period_end=month_end,
                amount=Decimal(RNG.randint(28, 34)) * Decimal(1_000_000),
                is_estimated=True,
                estimation_method='per-km estimate from trip distance',
                source=source,
            )
            OperatingCost.objects.create(
                driver=driver,
                cost_type='maintenance',
                period_start=month_start,
                period_end=month_end,
                amount=Decimal(RNG.randint(14, 20)) * Decimal(1_000_000),
                is_estimated=True,
                estimation_method='service-schedule prorating',
                source=source,
            )

    # -- incentives & offers ----------------------------------------------

    def _seed_incentives(self, driver, today):
        now = timezone.now()
        for spec in INCENTIVES:
            starts = now - dt.timedelta(days=2)
            deadline = now + dt.timedelta(days=spec['window'] - 2)
            incentive, _ = Incentive.objects.update_or_create(
                code=spec['code'],
                defaults={
                    'title': spec['title'],
                    'description': spec['description'],
                    'qualifying_criteria': {'market': 'Tehran'},
                    'exclusions': {},
                    'target_metric': spec['target_metric'],
                    'target_value': Decimal(spec['target_value']),
                    'measurement_window_days': spec['window'],
                    'starts_at': starts,
                    'deadline_at': deadline,
                    'expires_at': deadline + dt.timedelta(days=14),
                    'payout_rule': {'type': 'flat', 'amount': spec['payout_cap']},
                    'payout_cap': Decimal(spec['payout_cap']),
                    'markets': ['Tehran'],
                    'segments': [],
                    'cost_to_snapp_forecast': Decimal(spec['payout_cap']),
                    'funding_source': 'retention-budget-2026',
                    'status': 'live',
                    'eligibility_rule_version': 'elig-rules-v1',
                },
            )
            DriverOffer.objects.create(
                incentive=incentive,
                driver=driver,
                status=spec['offer_status'],
                sent_at=now - dt.timedelta(days=2),
                viewed_at=now - dt.timedelta(days=1)
                if spec['offer_status'] != 'sent'
                else None,
                accepted_at=now - dt.timedelta(days=1)
                if spec['offer_status'] == 'accepted'
                else None,
            )

    # -- recommendations ----------------------------------------------------

    def _seed_recommendations(self, driver):
        now = timezone.now()
        for spec in RECOMMENDATIONS:
            AIRecommendation.objects.create(
                driver=driver,
                recommendation_type=spec['recommendation_type'],
                action=spec['action'],
                evidence={'rule': 'demo-seed', 'window_days': 28},
                evidence_window_days=28,
                data_freshness={
                    'activity': (now - dt.timedelta(days=1)).isoformat()
                },
                confidence=Decimal(spec['confidence']),
                model_version='driveros-demo-v1',
                expected_benefit=spec['expected_benefit'],
                potential_cost='',
                status='delivered',
                expires_at=now + dt.timedelta(days=3),
            )
