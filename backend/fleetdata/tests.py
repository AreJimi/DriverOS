"""Tests for the read-only fleet snapshot API."""

import os
import tempfile

from django.contrib.auth import get_user_model
from rest_framework.test import APITestCase

from .models import DriverSnapshot


class FleetSnapshotApiTests(APITestCase):
    @classmethod
    def setUpTestData(cls):
        DriverSnapshot.objects.create(
            driver_id=9000001,
            data={
                'id': 9000001, 'city': 'QOM', 'st': 'Blocked',
                'seg': 'Churned/Blocked', 'cs': 'Churned', 'risk': 'High',
                'score': 95, 'last': 71,
                'why': [['another_job', 'inferred']],
                'r30': 0, 'rp30': 12, 'comm': 0, 'to14': -57, 'dq': 'Good',
            },
            source_file='DriverOS_Full_Dataset.xlsx',
        )
        DriverSnapshot.objects.create(
            driver_id=9000002,
            data={
                'id': 9000002, 'city': 'TAB', 'st': 'Active',
                'seg': 'New', 'cs': 'Active', 'risk': 'Low',
                'score': 33, 'last': 6,
                'pain': [
                    ['incentive_mismatch', 'medium', 'survey', '2026-09-27'],
                    ['fuel_cost', 'high', 'survey', '2026-11-01'],
                ],
                'r30': 40, 'rp30': 30, 'comm': 1184216, 'to14': 8, 'dq': 'Good',
            },
            source_file='DriverOS_Full_Dataset.xlsx',
        )
        cls.staff = get_user_model().objects.create_user(
            username='ops', password='x', is_staff=True,
        )

    def test_anonymous_denied_when_not_debug(self):
        # The test runner runs with DEBUG=False, so the dataset requires
        # an authenticated staff account outside the demo.
        response = self.client.get('/api/fleet/snapshots/')
        self.assertIn(response.status_code, (401, 403))

    def test_catalog_lists_summaries(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/snapshots/')
        self.assertEqual(response.status_code, 200)
        results = response.data['results']
        self.assertEqual(len(results), 2)
        first = results[0]
        self.assertEqual(first['driver_id'], 9000001)
        self.assertEqual(first['city'], 'QOM')
        self.assertEqual(first['risk'], 'High')
        self.assertNotIn('data', first)  # catalog only, no full document

    def test_catalog_filters(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/snapshots/?risk=low')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            [r['driver_id'] for r in response.data['results']], [9000002],
        )

    def test_catalog_extended_fields(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/snapshots/')
        rows = {r['driver_id']: r for r in response.data['results']}
        # main_need: most severe recent pain point wins (fuel_cost, high);
        # without pains the churn reason is used (another_job).
        self.assertEqual(rows[9000002]['main_need'], 'fuel_cost')
        self.assertEqual(rows[9000001]['main_need'], 'another_job')
        self.assertEqual(rows[9000002]['rides_last_30d'], 40)
        self.assertEqual(rows[9000002]['prev_rides_30d'], 30)
        self.assertEqual(rows[9000002]['commission_monthly'], 1184216)
        self.assertEqual(rows[9000002]['days_to_churn_line'], 8)
        self.assertEqual(rows[9000002]['data_quality'], 'Good')

    def test_catalog_segment_score_and_idle_filters(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/snapshots/?segment=new&min_score=10&max_days_idle=13')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            [r['driver_id'] for r in response.data['results']], [9000002],
        )

    def test_catalog_ordering(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/snapshots/?ordering=-score')
        self.assertEqual(
            [r['driver_id'] for r in response.data['results']], [9000001, 9000002],
        )
        response = self.client.get('/api/fleet/snapshots/?ordering=commission_monthly')
        self.assertEqual(
            [r['driver_id'] for r in response.data['results']], [9000001, 9000002],
        )
        # Unknown ordering keys are ignored (default driver_id order).
        response = self.client.get('/api/fleet/snapshots/?ordering=password')
        self.assertEqual(
            [r['driver_id'] for r in response.data['results']], [9000001, 9000002],
        )

    def test_full_page_returns_documents(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/snapshots/?limit=10&full=1')
        self.assertEqual(response.status_code, 200)
        results = response.data['results']
        self.assertEqual(results[0]['data']['id'], 9000001)
        self.assertEqual(results[0]['data']['risk'], 'High')

    def test_detail_and_404(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/snapshots/9000002/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data['driver_id'], 9000002)
        self.assertEqual(response.data['data']['city'], 'TAB')
        response = self.client.get('/api/fleet/snapshots/1/')
        self.assertEqual(response.status_code, 404)

    def test_stats(self):
        self.client.force_authenticate(self.staff)
        response = self.client.get('/api/fleet/stats/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data['drivers'], 2)
        self.assertEqual(response.data['min_driver_id'], 9000001)
        self.assertEqual(response.data['max_driver_id'], 9000002)


class DatasetLinkedDriverTests(APITestCase):
    """Driver-facing endpoints serve the imported dataset for
    dataset-linked drivers (driver_ref = dataset id)."""

    @classmethod
    def setUpTestData(cls):
        from driveros.models import Driver

        cls.user = get_user_model().objects.create_user(
            username='dataset-driver', password='test-pass-123',
        )
        cls.driver = Driver.objects.create(
            driver_ref='9000002',
            city='Tehran',  # deliberately wrong; the dataset knows better
            account_status='active',
            user=cls.user,
        )
        # Real dataset numbers for driver 9000002.
        DriverSnapshot.objects.create(
            driver_id=9000002,
            data={
                'id': 9000002, 'city': 'TAB', 'st': 'Active', 'seg': 'New',
                'cs': 'Active', 'risk': 'Low', 'score': 33,
                'r30': 40, 'rp30': 30, 'ad30': 6, 'last': 6, 'to14': 8,
                'hrs': 29.4, 'km': 520.9,
                'gross': 5921080, 'comm': 1184216, 'bonus': 0,
                'fuel': 468183, 'maint': 125737, 'net': 4142944,
            },
            source_file='DriverOS_Full_Dataset.xlsx',
        )

    def test_profile_city_from_dataset(self):
        self.client.force_login(self.user)
        response = self.client.get('/api/v1/drivers/me/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['city'], 'TAB')

    def test_activity_summary_from_dataset(self):
        self.client.force_login(self.user)
        response = self.client.get('/api/v1/activity/summary/')
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body['completed_trips'], 40)
        self.assertEqual(body['active_days'], 6)
        self.assertEqual(body['days_since_last_trip'], 6)
        self.assertEqual(body['online_minutes'], 1764)  # 29.4 h
        self.assertFalse(body['has_missing_components'])

    def test_activity_summary_custom_period_stays_relational(self):
        self.client.force_login(self.user)
        response = self.client.get(
            '/api/v1/activity/summary/?start=2026-01-01&end=2026-01-30'
        )
        self.assertEqual(response.status_code, 200)
        # No relational trips exist: the custom window reports zeros,
        # not the dataset's 30-day window.
        self.assertEqual(response.json()['completed_trips'], 0)

    def test_earnings_summary_from_dataset(self):
        self.client.force_login(self.user)
        response = self.client.get('/api/v1/earnings/summary/')
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body['currency'], 'IRT')  # dataset is Toman
        self.assertEqual(body['gross_fares'], '5921080.00')
        self.assertEqual(body['commissions'], '1184216.00')
        self.assertEqual(body['estimated_driver_net'], '4142944.00')
        self.assertFalse(body['has_missing_components'])

    def test_churn_status_from_dataset(self):
        self.client.force_login(self.user)
        response = self.client.get('/api/v1/segments/churn_status/')
        self.assertEqual(response.status_code, 200)
        body = response.json()
        # 6 days idle: Active but approaching is not yet true (6 < 10).
        self.assertEqual(body['state'], 'healthy')
        self.assertEqual(body['days_since_last_trip'], 6)
        self.assertEqual(body['evidence']['source'], 'management_dataset')

    def test_churn_status_churned_from_dataset(self):
        from driveros.models import Driver
        from fleetdata.models import DriverSnapshot

        user2 = get_user_model().objects.create_user(
            username='dataset-churned', password='test-pass-123',
        )
        Driver.objects.create(
            driver_ref='9000001', city='Tehran', user=user2,
            account_status='active',
        )
        DriverSnapshot.objects.create(
            driver_id=9000001,
            data={
                'id': 9000001, 'city': 'QOM', 'st': 'Blocked',
                'cs': 'Churned', 'risk': 'High', 'score': 95, 'last': 71,
            },
            source_file='DriverOS_Full_Dataset.xlsx',
        )
        self.client.force_login(user2)
        response = self.client.get('/api/v1/segments/churn_status/')
        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body['state'], 'churned')
        self.assertEqual(body['days_since_last_trip'], 71)

    def test_non_numeric_ref_falls_back_to_relational(self):
        from driveros.models import Driver

        user3 = get_user_model().objects.create_user(
            username='seed-driver', password='test-pass-123',
        )
        Driver.objects.create(
            driver_ref='D-DEV-001', city='Tehran', user=user3,
            account_status='active',
        )
        self.client.force_login(user3)
        response = self.client.get('/api/v1/activity/summary/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['completed_trips'], 0)


class ImportMaterializesDriverShellsTests(APITestCase):
    """The import creates an identity Driver row per dataset driver so
    staff tooling (inspection picker, ?driver_ref= reads) can address
    the whole fleet, not just manually created demo rows."""

    def test_import_creates_driver_shells(self):
        import openpyxl
        from django.core.management import call_command
        from driveros.models import Driver

        wb = openpyxl.Workbook()
        ws = wb.active
        ws.title = 'Drivers_Extended'
        ws.append([
            'Driver_ID', 'City', 'Account_Status',
            'Segment_Rule_Recalculated', 'Activity_Segment', 'Churn_Status',
            'Churn_Risk_Score', 'Churn_Risk_Level', 'Last_Trip_Days_Ago',
            'Join_Date', 'Rides_Last_30', 'Active_Days_Last_30',
            'Online_Hours_30d', 'Gross_Income_30d_Toman',
            'Commission_30d_Toman', 'Bonus_Income_30d_Toman',
            'Fuel_Cost_30d_Toman', 'Maintenance_Cost_30d_Toman',
            'Estimated_Net_Income_30d_Toman',
        ])
        ws.append([
            9100001, 'THR', 'Blocked', 'Churned/Blocked', 'Part-time',
            'Churned', 95, 'High', 71, '2024-04-11', 0, 0, 0, 0, 0, 500000,
            0, 0, 500000,
        ])
        fd, path = tempfile.mkstemp(suffix='.xlsx')
        os.close(fd)
        wb.save(path)
        try:
            call_command('import_management_data', file=path)
        finally:
            os.unlink(path)

        shell = Driver.objects.get(driver_ref='9100001')
        self.assertEqual(shell.city, 'THR')
        self.assertEqual(shell.account_status, 'suspended')  # Blocked
        self.assertEqual(shell.activity_status, 'churned')
        self.assertEqual(
            shell.source_ids, {'management_dataset': 9100001},
        )
        self.assertTrue(
            DriverSnapshot.objects.filter(driver_id=9100001).exists(),
        )

    def test_reimport_preserves_linked_user(self):
        import openpyxl
        from django.core.management import call_command
        from driveros.models import Driver

        wb = openpyxl.Workbook()
        ws = wb.active
        ws.title = 'Drivers_Extended'
        ws.append(['Driver_ID', 'City', 'Account_Status', 'Churn_Status'])
        ws.append([9100002, 'THR', 'Active', 'Active'])
        fd, path = tempfile.mkstemp(suffix='.xlsx')
        os.close(fd)
        wb.save(path)
        try:
            call_command('import_management_data', file=path)
            user = get_user_model().objects.create_user(username='shell-user')
            Driver.objects.filter(driver_ref='9100002').update(user=user)
            # Re-import: city/status refresh, but the user link stays.
            call_command('import_management_data', file=path)
        finally:
            os.unlink(path)
        shell = Driver.objects.get(driver_ref='9100002')
        self.assertEqual(shell.user_id, user.pk)
        self.assertEqual(shell.city, 'THR')
