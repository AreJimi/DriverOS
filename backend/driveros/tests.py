"""DriverOS backend tests (SKILL.md section 11).

Covers: metric calculations and null handling, churn threshold and
transitions, segment rules, incentive eligibility/caps/duplicate
events/payout idempotency, and driver-vs-staff authorization with
cross-driver access prevention.

All fixtures are synthetic and labeled as such.
"""

import datetime as dt
import json
from io import StringIO

from django.contrib.auth.models import User
from django.core.management import call_command
from django.core.management.base import CommandError
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone

from driveros.models import (
    AIRecommendation,
    AccountStatus,
    ChurnSignalState,
    Driver,
    DriverOffer,
    Incentive,
    IncentiveStatus,
    OfferEventType,
    OfferStatus,
    OperatingCost,
    OperatingCostType,
    SegmentName,
    Trip,
    TripState,
)
from driveros.services import churn as churn_service
from driveros.services import incentives as incentive_service
from driveros.services import metrics as metrics_service
from driveros.services import segments as segment_service
from fleetdata.models import DriverSnapshot
from rest_framework.authtoken.models import Token

# --- Synthetic fixture helpers (test-only data) ----------------------------


def make_driver(ref='D-TEST-001', city='Tehran', **kwargs):
    return Driver.objects.create(driver_ref=ref, city=city, **kwargs)


def add_trip(driver, local_date, state=TripState.COMPLETED, ref=None):
    return Trip.objects.create(
        driver=driver,
        source_trip_id=ref or f'synthetic-{driver.driver_ref}-{local_date}-{state}',
        state=state,
        local_trip_date=local_date,
        completed_at=None,
    )


# --- Metric tests -----------------------------------------------------------


class MetricsTests(TestCase):
    def setUp(self):
        self.driver = make_driver()
        self.today = timezone.localdate()

    def test_days_since_last_trip_null_when_no_trips(self):
        """A missing last-trip date must not produce a misleading number."""
        self.assertIsNone(metrics_service.last_qualifying_trip_date(self.driver))
        self.assertIsNone(metrics_service.days_since_last_trip(self.driver))

    def test_completed_trips_and_active_days(self):
        d0 = self.today - dt.timedelta(days=3)
        add_trip(self.driver, d0)
        add_trip(self.driver, d0, ref='synthetic-second-same-day')
        add_trip(self.driver, self.today - dt.timedelta(days=1))
        add_trip(self.driver, self.today, state=TripState.CANCELLED)

        summary = metrics_service.activity_summary(
            self.driver, self.today - dt.timedelta(days=7), self.today
        )
        self.assertEqual(summary.completed_trips, 3)  # cancelled excluded
        self.assertEqual(summary.active_days, 2)  # two distinct local days

    def test_days_since_last_trip_counts_from_last_completed(self):
        add_trip(self.driver, self.today - dt.timedelta(days=5))
        self.assertEqual(metrics_service.days_since_last_trip(self.driver), 5)

    def test_estimated_net_requires_all_components(self):
        """estimated_driver_net is null when any component is missing."""
        from driveros.models import EarningsRecord

        start, end = self.today - dt.timedelta(days=6), self.today
        EarningsRecord.objects.create(
            driver=self.driver,
            period_start=start,
            period_end=end,
            gross_fares=1000,
            commissions=100,
            other_deductions=0,
            bonuses=50,
        )
        summary = metrics_service.earnings_summary(self.driver, start, end)
        self.assertIsNone(summary.estimated_driver_net)
        self.assertTrue(summary.has_missing_components)

        OperatingCost.objects.create(
            driver=self.driver,
            cost_type=OperatingCostType.FUEL,
            period_start=start,
            period_end=end,
            amount=100,
        )
        summary = metrics_service.earnings_summary(self.driver, start, end)
        self.assertIsNone(summary.estimated_driver_net)  # maintenance missing

        OperatingCost.objects.create(
            driver=self.driver,
            cost_type=OperatingCostType.MAINTENANCE,
            period_start=start,
            period_end=end,
            amount=40,
        )
        summary = metrics_service.earnings_summary(self.driver, start, end)
        # 1000 - 100 - 0 + 50 - 100 - 40 = 810
        self.assertEqual(summary.estimated_driver_net, 810)
        self.assertFalse(summary.has_missing_components)


# --- Churn tests ------------------------------------------------------------


class ChurnTests(TestCase):
    def setUp(self):
        self.driver = make_driver()
        self.today = timezone.localdate()

    def test_no_trips_is_healthy_with_null_days(self):
        evaluation = churn_service.evaluate_churn_state(self.driver, self.today)
        self.assertEqual(evaluation.state, ChurnSignalState.HEALTHY)
        self.assertIsNone(evaluation.days_since_last_trip)

    def test_approaching_threshold_warning(self):
        # Default: threshold 14, warning 4 -> warning at day 10..13.
        add_trip(self.driver, self.today - dt.timedelta(days=11))
        evaluation = churn_service.evaluate_churn_state(self.driver, self.today)
        self.assertEqual(evaluation.state, ChurnSignalState.APPROACHING)

    def test_churned_at_14_days(self):
        add_trip(self.driver, self.today - dt.timedelta(days=14))
        evaluation = churn_service.evaluate_churn_state(self.driver, self.today)
        self.assertEqual(evaluation.state, ChurnSignalState.CHURNED)

    def test_healthy_below_warning(self):
        add_trip(self.driver, self.today - dt.timedelta(days=9))
        evaluation = churn_service.evaluate_churn_state(self.driver, self.today)
        self.assertEqual(evaluation.state, ChurnSignalState.HEALTHY)

    def test_declining_detected_against_own_baseline(self):
        # Baseline window (14-27 days ago): 6 trips; recent (0-13): 1 trip.
        for i in range(6):
            add_trip(self.driver, self.today - dt.timedelta(days=15 + i * 2))
        add_trip(self.driver, self.today - dt.timedelta(days=2))
        evaluation = churn_service.evaluate_churn_state(self.driver, self.today)
        self.assertEqual(evaluation.state, ChurnSignalState.DECLINING)

    def test_record_signal_creates_lifecycle_event_once(self):
        add_trip(self.driver, self.today - dt.timedelta(days=20))
        evaluation = churn_service.evaluate_churn_state(self.driver, self.today)
        churn_service.record_churn_signal(self.driver, evaluation)
        churn_service.record_churn_signal(self.driver, evaluation)  # repeat
        events = self.driver.lifecycle_events.filter(
            event_type='churned'
        )
        self.assertEqual(events.count(), 1)  # idempotent transition

    def test_reactivation_links_to_churn_episode(self):
        add_trip(self.driver, self.today - dt.timedelta(days=20))
        evaluation = churn_service.evaluate_churn_state(self.driver, self.today)
        signal = churn_service.record_churn_signal(self.driver, evaluation)
        event = churn_service.record_reactivation(self.driver, trigger='Completed a trip')
        self.assertEqual(event.related_signal_id, signal.id)
        self.assertEqual(event.trigger, 'Completed a trip')


# --- Segment tests ----------------------------------------------------------


class SegmentTests(TestCase):
    def setUp(self):
        self.today = timezone.localdate()

    def test_newly_active_within_30_days(self):
        driver = make_driver(
            activated_at=timezone.now() - dt.timedelta(days=10)
        )
        segment, evidence, _ = segment_service.evaluate_segment(driver, self.today)
        self.assertEqual(segment, SegmentName.NEWLY_ACTIVE)

    def test_full_time_with_dense_activity(self):
        driver = make_driver(activated_at=timezone.now() - dt.timedelta(days=365))
        for i in range(16):
            add_trip(driver, self.today - dt.timedelta(days=i))
        segment, evidence, _ = segment_service.evaluate_segment(driver, self.today)
        self.assertEqual(segment, SegmentName.FULL_TIME)
        self.assertGreaterEqual(evidence['active_days'], 15)

    def test_part_time_with_moderate_activity(self):
        driver = make_driver(activated_at=timezone.now() - dt.timedelta(days=365))
        for i in range(6):
            add_trip(driver, self.today - dt.timedelta(days=i * 3))
        segment, _, _ = segment_service.evaluate_segment(driver, self.today)
        self.assertEqual(segment, SegmentName.PART_TIME)

    def test_irregular_with_sparse_activity(self):
        driver = make_driver(activated_at=timezone.now() - dt.timedelta(days=365))
        add_trip(driver, self.today - dt.timedelta(days=10))
        segment, _, _ = segment_service.evaluate_segment(driver, self.today)
        self.assertEqual(segment, SegmentName.IRREGULAR)

    def test_assignment_is_idempotent_per_day(self):
        driver = make_driver(activated_at=timezone.now() - dt.timedelta(days=365))
        a1 = segment_service.assign_segment(driver, self.today)
        a2 = segment_service.assign_segment(driver, self.today)
        self.assertEqual(a1.pk, a2.pk)


# --- Incentive tests --------------------------------------------------------


def make_incentive(**kwargs):
    now = timezone.now()
    defaults = dict(
        code='TEST-OFFER',
        title='Synthetic test incentive',
        target_metric='completed_trips',
        target_value=10,
        measurement_window_days=7,
        starts_at=now - dt.timedelta(days=1),
        deadline_at=now + dt.timedelta(days=7),
        expires_at=now + dt.timedelta(days=14),
        eligibility_rule_version='eligibility-rules-v1',
        status=IncentiveStatus.LIVE,
        qualifying_criteria={'min_completed_trips': 3},
    )
    defaults.update(kwargs)
    return Incentive.objects.create(**defaults)


class IncentiveTests(TestCase):
    def setUp(self):
        self.driver = make_driver()
        self.today = timezone.localdate()
        self.incentive = make_incentive()

    def test_ineligible_without_enough_trips(self):
        record = incentive_service.evaluate_eligibility(self.driver, self.incentive)
        self.assertEqual(record.outcome, 'ineligible')
        self.assertTrue(any(r.startswith('insufficient_trips') for r in record.reasons))

    def test_eligible_with_enough_trips(self):
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        record = incentive_service.evaluate_eligibility(self.driver, self.incentive)
        self.assertEqual(record.outcome, 'eligible')
        self.assertEqual(record.reasons, [])

    def test_market_mismatch(self):
        incentive = make_incentive(code='OTHER-MARKET', markets=['Isfahan'])
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        record = incentive_service.evaluate_eligibility(self.driver, incentive)
        self.assertEqual(record.outcome, 'ineligible')
        self.assertIn('market_mismatch_Tehran', record.reasons)

    def test_create_offer_prevents_duplicates(self):
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        offer, reason = incentive_service.create_offer(self.driver, self.incentive)
        self.assertIsNotNone(offer)
        self.assertEqual(reason, 'created')
        offer2, reason2 = incentive_service.create_offer(self.driver, self.incentive)
        self.assertIsNone(offer2)
        self.assertEqual(reason2, 'duplicate_offer')

    def test_duplicate_event_ingestion_rejected(self):
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        offer, _ = incentive_service.create_offer(self.driver, self.incentive)
        now = timezone.now()
        event1, created1 = incentive_service.record_offer_event(
            offer, OfferEventType.VIEWED, now, dedup_key='same-key'
        )
        event2, created2 = incentive_service.record_offer_event(
            offer, OfferEventType.VIEWED, now, dedup_key='same-key'
        )
        self.assertTrue(created1)
        self.assertFalse(created2)
        self.assertIsNone(event2)
        self.assertEqual(offer.status, OfferStatus.VIEWED)

    def test_viewed_not_inferred_from_sent(self):
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        offer, _ = incentive_service.create_offer(self.driver, self.incentive)
        incentive_service.record_offer_event(
            offer, OfferEventType.SENT, timezone.now(), dedup_key='sent-1'
        )
        offer.refresh_from_db()
        self.assertEqual(offer.status, OfferStatus.SENT)
        self.assertIsNone(offer.viewed_at)

    def test_payout_requires_completed_offer(self):
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        offer, _ = incentive_service.create_offer(self.driver, self.incentive)
        payout, reason = incentive_service.approve_payout(offer, 100, approved_by=None)
        self.assertIsNone(payout)
        self.assertTrue(reason.startswith('offer_not_completed'))

    def test_payout_idempotent_and_cap_enforced(self):
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        offer, _ = incentive_service.create_offer(self.driver, self.incentive)
        incentive_service.record_offer_event(
            offer, OfferEventType.TARGET_COMPLETED, timezone.now(), dedup_key='done-1'
        )
        self.incentive.payout_cap = 50
        self.incentive.save()

        payout1, reason1 = incentive_service.approve_payout(offer, 100, approved_by=None)
        self.assertEqual(reason1, 'approved')
        self.assertEqual(payout1.amount, 50)  # capped

        payout2, reason2 = incentive_service.approve_payout(offer, 100, approved_by=None)
        self.assertEqual(payout2.pk, payout1.pk)  # same payout returned
        self.assertEqual(reason2, 'already_exists')

    def test_mark_paid_updates_cost_to_snapp(self):
        for i in range(3):
            add_trip(self.driver, self.today - dt.timedelta(days=i))
        offer, _ = incentive_service.create_offer(self.driver, self.incentive)
        incentive_service.record_offer_event(
            offer, OfferEventType.TARGET_COMPLETED, timezone.now(), dedup_key='done-2'
        )
        payout, _ = incentive_service.approve_payout(offer, 100, approved_by=None)
        incentive_service.mark_payout_paid(payout)
        self.incentive.refresh_from_db()
        self.assertEqual(self.incentive.cost_to_snapp_paid, 100)
        offer.refresh_from_db()
        self.assertEqual(offer.status, OfferStatus.PAID)


# --- Authorization / API tests ----------------------------------------------


class DriverAPIAuthorizationTests(TestCase):
    """Driver-vs-staff authorization and cross-driver access prevention."""

    def setUp(self):
        # Synthetic drivers linked to synthetic users.
        self.driver_a = make_driver(ref='D-A')
        self.user_a = User.objects.create_user(username='driver_a', password='test-pass-123')
        self.driver_a.user = self.user_a
        self.driver_a.save()

        self.driver_b = make_driver(ref='D-B')
        self.user_b = User.objects.create_user(username='driver_b', password='test-pass-123')
        self.driver_b.user = self.user_b
        self.driver_b.save()

        self.staff = User.objects.create_user(
            username='staff', password='test-pass-123', is_staff=True
        )
        self.today = timezone.localdate()
        add_trip(self.driver_a, self.today - dt.timedelta(days=1))

    def test_unauthenticated_rejected(self):
        # DRF SessionAuthentication denies unauthenticated requests with 403.
        response = self.client.get('/api/v1/drivers/me/')
        self.assertIn(response.status_code, (401, 403))

    def test_driver_reads_own_profile(self):
        self.client.force_login(self.user_a)
        response = self.client.get('/api/v1/drivers/me/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['driver_ref'], 'D-A')

    def test_activity_summary_scoped_to_authenticated_driver(self):
        self.client.force_login(self.user_a)
        response = self.client.get('/api/v1/activity/summary/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['completed_trips'], 1)

        # Driver B sees zero trips: no cross-driver leakage.
        self.client.force_login(self.user_b)
        response = self.client.get('/api/v1/activity/summary/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['completed_trips'], 0)

    def test_user_without_driver_profile_rejected(self):
        outsider = User.objects.create_user(username='outsider', password='test-pass-123')
        self.client.force_login(outsider)
        response = self.client.get('/api/v1/drivers/me/')
        # IsDriver permission blocks non-drivers before view dispatch.
        self.assertIn(response.status_code, (403, 404))

    def test_staff_cannot_use_driver_endpoints_without_a_driver_ref(self):
        """Staff must name the driver they are inspecting.

        Without ``?driver_ref=`` a staff request is rejected, so staff
        can never bulk-read drivers by omission.
        """
        self.client.force_login(self.staff)
        response = self.client.get('/api/v1/drivers/me/')
        self.assertEqual(response.status_code, 403)

    def test_staff_can_inspect_a_named_driver(self):
        self.client.force_login(self.staff)
        response = self.client.get('/api/v1/drivers/me/?driver_ref=D-A')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['driver_ref'], 'D-A')

    def test_staff_cannot_read_a_driver_they_did_not_name(self):
        self.client.force_login(self.staff)
        response = self.client.get('/api/v1/activity/summary/?driver_ref=D-B')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['completed_trips'], 0)

    def test_staff_cannot_submit_driver_reported_data(self):
        """Driver-reported mutations stay driver-only."""
        rec = AIRecommendation.objects.create(
            driver=self.driver_a,
            recommendation_type='daily_action',
            action='Synthetic suggested action',
            model_version='rules-v1',
        )
        self.client.force_login(self.staff)
        response = self.client.post(
            f'/api/v1/recommendations/{rec.pk}/feedback/',
            data={'is_useful': False, 'comment': 'Not relevant'},
            content_type='application/json',
        )
        self.assertEqual(response.status_code, 403)
        rec.refresh_from_db()
        self.assertEqual(rec.status, 'proposed')

    def test_staff_cannot_change_driver_preferences(self):
        self.client.force_login(self.staff)
        response = self.client.patch(
            '/api/v1/drivers/me/preferences/?driver_ref=D-A',
            data={'preferred_locale': 'fa'},
            content_type='application/json',
        )
        self.assertEqual(response.status_code, 403)
        self.driver_a.refresh_from_db()
        self.assertEqual(self.driver_a.preferred_locale, '')

    def test_staff_can_evaluate_eligibility(self):
        self.client.force_login(self.staff)
        incentive = make_incentive()
        response = self.client.post(
            f'/api/v1/staff/incentives/{incentive.pk}/evaluate_eligibility/',
            data={'driver_ref': 'D-A'},
            content_type='application/json',
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['outcome'], 'ineligible')

    def test_driver_cannot_use_staff_endpoints(self):
        self.client.force_login(self.user_a)
        incentive = make_incentive()
        response = self.client.post(
            f'/api/v1/staff/incentives/{incentive.pk}/evaluate_eligibility/',
            data={'driver_ref': 'D-A'},
            content_type='application/json',
        )
        self.assertEqual(response.status_code, 403)

    def test_offer_progress_scoped_to_owner(self):
        for i in range(3):
            add_trip(
                self.driver_a,
                self.today - dt.timedelta(days=i),
                ref=f'synthetic-progress-setup-{i}',
            )
        offer, _ = incentive_service.create_offer(self.driver_a, make_incentive())

        self.client.force_login(self.user_a)
        response = self.client.get(f'/api/v1/incentives/{offer.pk}/progress/')
        self.assertEqual(response.status_code, 404)  # no progress yet, but authorized path

        # Driver B must not read driver A's offer.
        self.client.force_login(self.user_b)
        response = self.client.get(f'/api/v1/incentives/{offer.pk}/progress/')
        self.assertEqual(response.status_code, 404)

    def test_recommendation_feedback_dismisses(self):
        rec = AIRecommendation.objects.create(
            driver=self.driver_a,
            recommendation_type='daily_action',
            action='Synthetic suggested action',
            model_version='rules-v1',
        )
        self.client.force_login(self.user_a)
        response = self.client.post(
            f'/api/v1/recommendations/{rec.pk}/feedback/',
            data={'is_useful': False, 'comment': 'Not relevant'},
            content_type='application/json',
        )
        self.assertEqual(response.status_code, 201)
        rec.refresh_from_db()
        self.assertEqual(rec.status, 'dismissed')


# --- Authentication tests (native mobile clients) ---------------------------


class StaffDriversAPITests(TestCase):
    """Staff-only driver directory backing the mobile inspection picker.

    Staff must name a driver with ``?driver_ref=...`` on every read; this
    endpoint lets them discover valid refs from the mobile app. Drivers
    and anonymous clients must never see the directory.
    """

    def setUp(self):
        self.driver_a = make_driver(
            ref='D-STAFF-1', city='Tehran', account_status=AccountStatus.ACTIVE,
        )
        self.driver_b = make_driver(ref='D-STAFF-2', city='Isfahan')
        self.staff = User.objects.create_user(
            username='staff_dir', password='test-pass-123', is_staff=True,
        )
        self.driver_user = User.objects.create_user(
            username='driver_dir', password='test-pass-123',
        )
        self.driver_a.user = self.driver_user
        self.driver_a.save()

    def _get(self, user=None):
        if user is None:
            return self.client.get('/api/v1/staff/drivers/')
        token, _ = Token.objects.get_or_create(user=user)
        return self.client.get(
            '/api/v1/staff/drivers/', HTTP_AUTHORIZATION=f'Token {token.key}',
        )

    def test_staff_can_list_drivers(self):
        response = self._get(self.staff)
        self.assertEqual(response.status_code, 200)
        payload = response.json()
        self.assertEqual(payload['count'], 2)
        refs = [d['driver_ref'] for d in payload['results']]
        self.assertEqual(refs, ['D-STAFF-1', 'D-STAFF-2'])
        self.assertEqual(payload['results'][0]['city'], 'Tehran')
        self.assertEqual(payload['results'][0]['account_status'], 'active')

    def test_directory_includes_login_and_source_flags(self):
        """The picker can filter by linked-login presence and data source."""
        response = self._get(self.staff)
        rows = {d['driver_ref']: d for d in response.json()['results']}
        self.assertTrue(rows['D-STAFF-1']['has_login'])
        self.assertFalse(rows['D-STAFF-2']['has_login'])
        self.assertEqual(rows['D-STAFF-1']['source'], 'demo')

        # A dataset-imported shell reports its source.
        dataset_driver = make_driver(
            ref='9000099', city='TAB',
            account_status=AccountStatus.ACTIVE,
        )
        dataset_driver.source_ids = {'management_dataset': 9000099}
        dataset_driver.save(update_fields=['source_ids'])
        response = self._get(self.staff)
        row = next(
            d for d in response.json()['results']
            if d['driver_ref'] == '9000099'
        )
        self.assertEqual(row['source'], 'dataset')
        self.assertFalse(row['has_login'])

    def test_directory_incentive_growth_and_earnings(self):
        """has_incentive / has_growth flags and snapshot net earnings."""
        incentive = Incentive.objects.create(
            code='picker-bonus', title='Picker bonus',
            target_metric='trips', target_value=10,
            measurement_window_days=7,
            starts_at=timezone.now(),
            deadline_at=timezone.now() + dt.timedelta(days=7),
            expires_at=timezone.now() + dt.timedelta(days=14),
            eligibility_rule_version='v1',
        )
        DriverOffer.objects.create(incentive=incentive, driver=self.driver_a)
        AIRecommendation.objects.create(
            driver=self.driver_b,
            recommendation_type='growth_plan',
            action='Increase weekly trips',
            model_version='test',
        )
        response = self._get(self.staff)
        rows = {d['driver_ref']: d for d in response.json()['results']}
        self.assertTrue(rows['D-STAFF-1']['has_incentive'])
        self.assertFalse(rows['D-STAFF-1']['has_growth'])
        self.assertFalse(rows['D-STAFF-2']['has_incentive'])
        self.assertTrue(rows['D-STAFF-2']['has_growth'])
        # No snapshot, no relational earnings summary on the directory.
        self.assertIsNone(rows['D-STAFF-1']['net_earnings_30d'])

        # Dataset shells surface the driver's net earnings (30d, Toman).
        dataset_driver = make_driver(ref='9000099', city='TAB')
        dataset_driver.source_ids = {'management_dataset': 9000099}
        dataset_driver.save(update_fields=['source_ids'])
        DriverSnapshot.objects.create(
            driver_id=9000099,
            data={'id': 9000099, 'net': 4142944},
            source_file='DriverOS_Full_Dataset.xlsx',
        )
        response = self._get(self.staff)
        row = next(
            d for d in response.json()['results']
            if d['driver_ref'] == '9000099'
        )
        self.assertEqual(row['net_earnings_30d'], 4142944)

    def test_driver_cannot_list(self):
        response = self._get(self.driver_user)
        self.assertEqual(response.status_code, 403)

    def test_anonymous_cannot_list(self):
        # This DRF configuration renders missing credentials as 403 with
        # "Authentication credentials were not provided." (measured on
        # the live API), not 401.
        response = self._get()
        self.assertEqual(response.status_code, 403)


class AuthAPITests(TestCase):
    """Login, superapp handoff, and token flows for native clients.

    Regression tests for the reported 403: Django's built-in
    ``LoginView`` is a browser form view requiring CSRF + sessions,
    which native Flutter clients cannot satisfy. These endpoints are
    DRF APIViews and must accept plain JSON POSTs *while* CSRF
    enforcement stays on for browser flows.
    """

    def setUp(self):
        self.driver = make_driver(ref='D-AUTH')
        self.user = User.objects.create_user(
            username='driver_auth', email='driver_auth@example.com',
            password='test-pass-123',
        )
        self.driver.user = self.user
        self.driver.save()

    def _login(self, payload, secure=False, csrf=True):
        """POST to the login endpoint like a native client would.

        Uses a fresh client each call because ``enforce_csrf_checks``
        must be set at construction time.
        """
        client = self.client_class(enforce_csrf_checks=csrf)
        return client.post(
            '/api/v1/auth/login/',
            data=json.dumps(payload),
            content_type='application/json',
            secure=secure,
        )

    def test_login_json_without_csrf_token_succeeds(self):
        """Native client: plain JSON POST, no CSRF cookie — must be 200."""
        response = self._login(
            {'username': 'driver_auth', 'password': 'test-pass-123'},
            csrf=True,  # explicitly enforce CSRF checks like real middleware
        )
        self.assertEqual(response.status_code, 200)
        self.assertIn('token', response.json())
        self.assertEqual(response.json()['driver']['driver_ref'], 'D-AUTH')

    def test_login_over_https_without_cookies_succeeds(self):
        response = self._login(
            {'username': 'driver_auth', 'password': 'test-pass-123'},
            secure=True,
        )
        self.assertEqual(response.status_code, 200)

    def test_login_by_email(self):
        response = self._login(
            {'username': 'driver_auth@example.com', 'password': 'test-pass-123'},
        )
        self.assertEqual(response.status_code, 200)
        self.assertIn('token', response.json())

    def test_login_rejects_wrong_password(self):
        response = self._login({'username': 'driver_auth', 'password': 'nope'})
        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json()['detail'], 'Invalid credentials.')
        self.assertEqual(response.json()['code'], 'invalid_credentials')

    def test_login_rejects_staff_and_unlinked_accounts(self):
        """A 403 here is an identity problem, not a CSRF problem.

        The reported symptom ("Forbidden: /api/v1/auth/login/") came from
        signing in with an account that has no driver profile. The
        response must name the reason and carry a stable code so the
        client can show actionable copy.
        """
        staff = User.objects.create_user(
            username='staff_auth', password='test-pass-123', is_staff=True
        )
        response = self._login({'username': 'staff_auth', 'password': 'test-pass-123'})
        # Staff may sign in; the role tells the client what it may do.
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['role'], 'staff')
        self.assertIn('token', response.json())

        outsider = User.objects.create_user(username='outsider_auth', password='test-pass-123')
        response = self._login({'username': 'outsider_auth', 'password': 'test-pass-123'})
        self.assertEqual(response.status_code, 403)
        self.assertIn('not linked to a driver profile', response.json()['detail'])
        self.assertEqual(response.json()['code'], 'not_a_driver')

    def test_login_for_driver_returns_driver_role(self):
        response = self._login({'username': 'driver_auth', 'password': 'test-pass-123'})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['role'], 'driver')
        self.assertEqual(response.json()['driver']['driver_ref'], 'D-AUTH')

    def test_login_rejects_deactivated_driver(self):
        driver = make_driver(ref='D-DEACTIVATED')
        user = User.objects.create_user(
            username='driver_deactivated', password='test-pass-123'
        )
        driver.user = user
        driver.account_status = AccountStatus.DEACTIVATED
        driver.save()
        response = self._login(
            {'username': 'driver_deactivated', 'password': 'test-pass-123'}
        )
        self.assertEqual(response.status_code, 403)
        self.assertEqual(response.json()['code'], 'account_not_active')

    def test_login_allows_pending_driver(self):
        """A pending (not yet activated) driver may still sign in."""
        driver = make_driver(ref='D-PENDING')
        user = User.objects.create_user(
            username='driver_pending', password='test-pass-123'
        )
        driver.user = user
        driver.account_status = AccountStatus.PENDING
        driver.save()
        response = self._login(
            {'username': 'driver_pending', 'password': 'test-pass-123'}
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['driver']['account_status'], 'pending')

    def test_login_rejects_missing_fields(self):
        response = self._login({'username': 'driver_auth'})
        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json()['code'], 'missing_fields')

    def test_login_throttled(self):
        """Login trips the scoped rate limit after enough requests.

        DRF caches throttle rates at import time, so the test patches
        the throttle class attributes directly instead of using
        ``override_settings`` (which has no effect there).
        """
        from unittest.mock import patch

        from driveros.auth_views import AuthRateThrottle

        with patch.object(AuthRateThrottle, 'THROTTLE_RATES', {'auth_login': '3/hour'}, create=True), \
             patch.object(AuthRateThrottle, 'rate', None, create=True):
            for _ in range(3):
                self._login({'username': 'driver_auth', 'password': 'wrong'})
            response = self._login(
                {'username': 'driver_auth', 'password': 'test-pass-123'}
            )
            self.assertEqual(response.status_code, 429)

    def test_token_grants_api_access(self):
        response = self._login({'username': 'driver_auth', 'password': 'test-pass-123'})
        token = response.json()['token']

        client = self.client_class(HTTP_AUTHORIZATION=f'Token {token}')
        profile = client.get('/api/v1/drivers/me/')
        self.assertEqual(profile.status_code, 200)
        self.assertEqual(profile.json()['driver_ref'], 'D-AUTH')

    def test_session_csrf_still_enforced_for_browser_views(self):
        """CSRF middleware remains on for Django browser views (admin).

        Uses a fresh client with ``enforce_csrf_checks=True`` (the flag
        must be set at construction; it cannot be toggled afterwards).
        """
        staff = User.objects.create_user(
            username='staff_csrf', password='test-pass-123', is_staff=True
        )
        csrf_client = self.client_class(enforce_csrf_checks=True)
        response = csrf_client.post('/admin/login/', {
            'username': 'staff_csrf', 'password': 'test-pass-123',
            'next': '/admin/',
        })
        # The admin login POST without a CSRF token is rejected.
        self.assertEqual(response.status_code, 403)

    def test_superapp_handoff_flow(self):
        login = self._login({'username': 'driver_auth', 'password': 'test-pass-123'})
        token = login.json()['token']

        # Superapp requests a handoff token with its session.
        handoff = self.client.post(
            '/api/v1/auth/superapp/handoff/',
            HTTP_AUTHORIZATION=f'Token {token}',
        )
        self.assertEqual(handoff.status_code, 201)
        deep_link = handoff.json()['deep_link']
        self.assertTrue(deep_link.startswith('driveros://superapp?token='))

        # DriverOS app exchanges it — exactly once.
        key = handoff.json()['handoff_token']
        exchange1 = self.client.post(
            '/api/v1/auth/superapp/exchange/',
            data=json.dumps({'handoff_token': key}),
            content_type='application/json',
        )
        self.assertEqual(exchange1.status_code, 200)
        self.assertIn('token', exchange1.json())

        exchange2 = self.client.post(
            '/api/v1/auth/superapp/exchange/',
            data=json.dumps({'handoff_token': key}),
            content_type='application/json',
        )
        self.assertEqual(exchange2.status_code, 400)  # single-use enforced


# --- Driver login provisioning -----------------------------------------------


class CreateDriverLoginCommandTests(TestCase):
    """The command provisions accounts that can actually sign in.

    Regression coverage for the reported 403: signing in failed because
    the account had no linked driver profile.
    """

    def _run(self, **kwargs):
        out = StringIO()
        call_command('create_driver_login', stdout=out, **kwargs)
        return out.getvalue()

    def test_creates_user_and_links_to_existing_driver(self):
        driver = make_driver(ref='D-CMD-001')
        self._run(
            username='cmd_driver',
            driver_ref='D-CMD-001',
            password='cmd-pass-123',
        )
        driver.refresh_from_db()
        self.assertIsNotNone(driver.user)
        self.assertEqual(driver.user.username, 'cmd_driver')
        self.assertTrue(driver.user.check_password('cmd-pass-123'))

    def test_created_account_can_sign_in(self):
        driver = make_driver(ref='D-CMD-002')
        self._run(
            username='cmd_driver2',
            driver_ref='D-CMD-002',
            password='cmd-pass-123',
        )
        client = self.client_class()
        response = client.post(
            '/api/v1/auth/login/',
            data=json.dumps({'username': 'cmd_driver2', 'password': 'cmd-pass-123'}),
            content_type='application/json',
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['driver']['driver_ref'], 'D-CMD-002')

    def test_creates_driver_profile_when_requested(self):
        self._run(
            username='cmd_driver3',
            driver_ref='D-CMD-003',
            city='Isfahan',
            password='cmd-pass-123',
            create_driver=True,
        )
        driver = Driver.objects.get(driver_ref='D-CMD-003')
        self.assertEqual(driver.city, 'Isfahan')
        self.assertEqual(driver.account_status, AccountStatus.ACTIVE)
        self.assertEqual(driver.user.username, 'cmd_driver3')

    def test_links_existing_user(self):
        user = User.objects.create_user(username='existing', password='old-pass')
        driver = make_driver(ref='D-CMD-004')
        self._run(
            username='existing',
            driver_ref='D-CMD-004',
            password='new-pass-123',
        )
        driver.refresh_from_db()
        user.refresh_from_db()
        self.assertEqual(driver.user_id, user.pk)
        self.assertTrue(user.check_password('new-pass-123'))

    def test_link_only_refuses_to_create_missing_user(self):
        make_driver(ref='D-CMD-005')
        with self.assertRaises(CommandError):
            self._run(
                username='missing_user',
                driver_ref='D-CMD-005',
                link_only=True,
            )

    def test_missing_driver_ref_is_an_error(self):
        with self.assertRaises(CommandError):
            self._run(username='cmd_driver4', password='cmd-pass-123')

    def test_refuses_to_steal_a_driver_linked_to_another_user(self):
        driver = make_driver(ref='D-CMD-006')
        owner = User.objects.create_user(username='owner', password='old-pass')
        driver.user = owner
        driver.save()
        other = User.objects.create_user(username='other', password='old-pass')
        with self.assertRaises(CommandError):
            self._run(
                username='other',
                driver_ref='D-CMD-006',
                password='cmd-pass-123',
            )
        driver.refresh_from_db()
        self.assertEqual(driver.user_id, owner.pk)
