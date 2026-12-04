"""Tests for the ML engine: features, model, guard, simulation, rollback.

Fixtures build synthetic snapshot documents (clearly labelled here —
SKILL.md 2.3: synthetic fixtures only in tests) with the compact field
names the imported dataset uses.
"""

from django.contrib.auth import get_user_model
from django.test import TestCase
from rest_framework.test import APITestCase

from fleetdata.models import DriverSnapshot
from mlengine.models import (
    AgentDecision,
    ModelVersion,
    SimulationRun,
    TrainingRun,
    TrainingRunStatus,
)
from mlengine.ml import features as feat
from mlengine.ml import logistic
from mlengine.services import llm_agent, pipeline, simulation
from mlengine.services.offers import (
    evaluate_all_offers,
    evaluate_offer,
    OFFER_BY_ID,
)


def synthetic_driver(driver_id: int, *, churned: bool = False,
                     blocked: bool = False, **overrides) -> dict:
    """A minimal-but-realistic driver document for tests."""
    doc = {
        'id': driver_id,
        'city': 'THR',
        'st': 'Blocked' if blocked else 'Active',
        'seg': overrides.pop('seg', 'Part-time'),
        'ten': 400,
        'r30': 40,
        'rp30': 38,
        'ad30': 12,
        'adp30': 12,
        'last': 20 if churned else 3,
        'to14': -6 if churned else 11,
        'cs': 'Churned' if churned else 'Active',
        'ep': 0,
        'score': 50,
        'risk': 'Medium',
        'chg': 5.2,
        'fare': 150000,
        'gross': 6000000,
        'rate': 0.2,
        'comm': 1200000,
        'bonus': 0,
        'fuel': 400000,
        'maint': 100000,
        'net': 4300000,
        'hrs': 30,
        'eph': 200000,
        'km': 800,
        'camp': 'Incentive-OptIn',
        't1': 5,
        'w1': 80000,
        't2': 9,
        'w2': 150000,
        'pay': 0,
        'recv': 0,
        'cost': 0,
        'fun': 'Viewed',
        'skip': None,
        'ifail': 0,
        'dl': 14,
        'dq': 'Good',
        'miss': None,
        'src': 'payments_db',
        'upd': 1,
        'rec': '',
        'wk': [10, 9, 10, 10, 9, 10, 10, 10],
        'wst': ['Normal'] * 8,
        'pain': [],
        'why': [],
        'tix': [],
        'pref': 'cash',
        'feas': 3,
        'time': 'morning',
        'react': None,
        'quote': None,
    }
    doc.update(overrides)
    return doc


class FeatureEngineeringTests(TestCase):
    def test_churned_driver_gets_label_one(self):
        self.assertEqual(feat.driver_label(synthetic_driver(1, churned=True)), 1)

    def test_active_driver_gets_label_zero(self):
        self.assertEqual(feat.driver_label(synthetic_driver(2)), 0)

    def test_blocked_drivers_are_excluded(self):
        self.assertIsNone(feat.driver_label(synthetic_driver(3, blocked=True)))

    def test_feature_row_vector_width_matches_names(self):
        built = feat.build_feature_row(synthetic_driver(4))
        self.assertIsNotNone(built)
        segment_value, numeric_values = built
        vector = feat.row_to_vector(segment_value, numeric_values)
        self.assertEqual(len(vector), len(feat.feature_names()))

    def test_recency_fields_are_not_features(self):
        # Leakage guard: the report forbids score/risk/last as model inputs.
        for excluded in ('score', 'risk', 'last', 'to14', 'fun', 'cost', 'rec'):
            self.assertNotIn(excluded, feat.feature_names())


class LogisticModelTests(TestCase):
    def setUp(self):
        docs = [
            synthetic_driver(i, churned=(i % 3 == 0)) for i in range(60)
        ]
        ds = feat.build_dataset(docs)
        (self.train_x, self.train_y), (self.test_x, self.test_y) = (
            logistic.time_based_split(ds['matrix'], ds['labels'], 42, 0.25)
        )
        self.model = logistic.fit(self.train_x, self.train_y)

    def test_probabilities_are_in_unit_range(self):
        for row in self.test_x:
            p = logistic.predict_proba(self.model, row)
            self.assertGreaterEqual(p, 0.0)
            self.assertLessEqual(p, 1.0)

    def test_training_is_deterministic(self):
        model_2 = logistic.fit(self.train_x, self.train_y)
        self.assertEqual(model_2['weights'], self.model['weights'])

    def test_metrics_shape(self):
        scores = [logistic.predict_proba(self.model, row) for row in self.test_x]
        metrics = logistic.evaluate(self.test_y, scores)
        self.assertTrue(0.0 <= metrics['auc'] <= 1.0)
        self.assertIn('confusion', metrics)
        curve = logistic.roc_curve(self.test_y, scores)
        self.assertGreaterEqual(len(curve), 2)


class FleetOffersEndpointTests(APITestCase):
    """GET /api/ml/fleet-offers/ — the mobile app's offer search source."""

    @classmethod
    def setUpTestData(cls):
        cls.staff = get_user_model().objects.create_user(
            username='staffer', password='x', is_staff=True)

    def setUp(self):
        self.client.force_login(self.staff)

    def _sim(self, version=1):
        mv = ModelVersion.objects.create(
            name='test-model', version=version, status='active',
            predictions=[{'driver_id': 1, 'p': 0.9, 'band': 'High', 'factors': []}],
        )
        return SimulationRun.objects.create(
            label='t', model_version=mv,
            policy={'target': 'high'},
            results={'assignments': [
                {'driver_id': 1, 'p': 0.9, 'offer_id': 'bonus',
                 'offer_name': 'Reachable-target bonus', 'cost': 52000,
                 'value': 66000, 'picked_by': 'llm:x'},
            ]},
        )

    def test_returns_offers_from_latest_active_simulation(self):
        self._sim(version=1)
        self._sim(version=2)  # newer → wins
        response = self.client.get('/api/ml/fleet-offers/')
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertEqual(len(data['offers']), 1)
        self.assertEqual(data['offers'][0]['driver_id'], 1)
        self.assertEqual(data['offers'][0]['offer_id'], 'bonus')
        self.assertIn('picked_by', data['offers'][0])

    def test_empty_when_no_simulation(self):
        response = self.client.get('/api/ml/fleet-offers/')
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['offers'], [])

    def test_rolled_back_simulations_are_excluded(self):
        sim = self._sim()
        sim.status = 'rolled_back'
        sim.save(update_fields=['status'])
        response = self.client.get('/api/ml/fleet-offers/')
        self.assertEqual(response.json()['offers'], [])


class OfferGuardTests(TestCase):
    def test_guard_blocks_unaffordable_offer(self):
        doc = synthetic_driver(10, comm=0, rate=0.0, rp30=0)
        offer = evaluate_offer(doc, OFFER_BY_ID['fuel'], churn_probability=0.9)
        self.assertFalse(offer['guard_ok'])
        self.assertFalse(offer['passes_commission_ceiling'])

    def test_cheap_offer_passes_for_valuable_driver(self):
        doc = synthetic_driver(11, comm=1200000)
        offer = evaluate_offer(doc, OFFER_BY_ID['call'], churn_probability=0.9)
        self.assertTrue(offer['guard_ok'])

    def test_ordering_puts_safe_first(self):
        doc = synthetic_driver(12, comm=1200000)
        offers = evaluate_all_offers(doc, 0.9)
        safe_flags = [o['guard_ok'] for o in offers]
        self.assertTrue(
            all(safe_flags[i] >= safe_flags[i + 1]
                for i in range(len(safe_flags) - 1))
        )


class SimulationTests(TestCase):
    def test_simulation_targets_and_computes_baseline(self):
        docs = [synthetic_driver(i, churned=(i % 5 == 0)) for i in range(20, 40)]
        docs[0]['cost'] = 300000  # a driver who was paid last campaign
        docs[1]['cost'] = 99999999  # wildly overpaid last campaign
        mv = ModelVersion.objects.create(
            name='test-model', version=1, status='active',
            predictions=[
                {'driver_id': d['id'], 'p': 0.9 if d['id'] % 3 == 0 else 0.1,
                 'band': 'High' if d['id'] % 3 == 0 else 'Low', 'factors': []}
                for d in docs
            ],
        )
        run = simulation.run_simulation(
            docs, model_version=mv,
            policy={'target': 'medium_and_high'}, label='test',
        )
        self.assertIsNotNone(run.pk)
        self.assertGreater(run.results['simulated']['targeted'], 0)
        # Every assignment passes the business guard.
        self.assertTrue(all(a['guard_ok'] for a in run.results['assignments']))
        # Baseline saw the two paid drivers, one of them overpaid.
        self.assertEqual(run.results['current']['paid_drivers'], 2)
        self.assertEqual(run.results['current']['overpaid_drivers'], 1)

    def test_budget_cap_limits_targeting(self):
        docs = [synthetic_driver(i) for i in range(50, 70)]
        mv = ModelVersion.objects.create(
            name='test-model', version=2, status='active',
            predictions=[
                {'driver_id': d['id'], 'p': 0.9, 'band': 'High', 'factors': []}
                for d in docs
            ],
        )
        unlimited = simulation.run_simulation(docs, mv, {'target': 'all'})
        capped = simulation.run_simulation(
            docs, mv, {'target': 'all', 'budget_cap': 500000})
        self.assertLess(
            capped.results['simulated']['targeted'],
            unlimited.results['simulated']['targeted'],
        )

    def test_rollback_marks_run(self):
        docs = [synthetic_driver(80)]
        mv = ModelVersion.objects.create(
            name='test-model', version=3, status='active',
            predictions=[
                {'driver_id': 80, 'p': 0.9, 'band': 'High', 'factors': []}
            ],
        )
        run = simulation.run_simulation(docs, mv, {'target': 'all'})
        rolled = simulation.rollback_simulation(run.pk)
        self.assertEqual(rolled.status, 'rolled_back')


class LLMAgentTests(TestCase):
    def _doc(self):
        return synthetic_driver(90, comm=1200000)

    def test_rule_engine_is_always_available(self):
        agents = llm_agent.available_agents()
        local = next(a for a in agents if a['id'] == 'local-rules')
        self.assertTrue(local['available'])

    def test_select_offer_persists_guard_ok_decision(self):
        doc = self._doc()
        decision = llm_agent.select_offer(doc, 0.9, llm_id='local-rules')
        self.assertTrue(decision['ok'])
        self.assertTrue(decision['offer']['guard_ok'])
        self.assertFalse(decision['simulated'])
        self.assertEqual(AgentDecision.objects.count(), 1)
        stored = AgentDecision.objects.first()
        self.assertEqual(stored.driver_id, doc['id'])
        self.assertTrue(stored.guard_ok)

    def test_remote_llm_without_key_falls_back_labelled(self):
        doc = self._doc()
        decision = llm_agent.select_offer(
            doc, 0.9, llm_id='openai-gpt-4o-mini')
        self.assertTrue(decision['ok'])
        self.assertTrue(decision['simulated'])
        self.assertIn('no API key', decision['reasoning'])

    def test_brief_has_no_identifiers(self):
        brief = llm_agent.build_brief(self._doc(), 0.5)
        self.assertNotIn('id', brief)
        self.assertNotIn('driver_id', brief)


class PipelineStatusTests(TestCase):
    def test_pipeline_runs_synchronously_and_stages_complete(self):
        docs = [synthetic_driver(i, churned=(i % 4 == 0)) for i in range(100, 130)]
        for doc in docs:
            DriverSnapshot.objects.create(driver_id=doc['id'], data=doc)

        run = TrainingRun.objects.create(
            stages=[
                {'name': stage, 'state': 'pending', 'note': '', 'progress': 0}
                for stage in pipeline.STAGES
            ],
            log=[],
        )
        result = pipeline.run_pipeline(run)
        run.refresh_from_db()
        self.assertEqual(run.status, TrainingRunStatus.SUCCEEDED, run.error)
        self.assertEqual(run.progress, 100)
        self.assertTrue(result['metrics'].get('auc'))
        self.assertIsNotNone(run.model_version)
        self.assertGreater(len(run.model_version.predictions), 0)
        self.assertEqual(
            [s['state'] for s in run.stages],
            ['done'] * len(pipeline.STAGES),
        )
        # Stage 6 stored an auto simulation.
        self.assertGreater(
            SimulationRun.objects.filter(
                model_version=run.model_version).count(), 0)
        # A simulation can be marked rolled back.
        sim = SimulationRun.objects.first()
        self.assertEqual(simulation.rollback_simulation(sim.pk).status,
                         'rolled_back')

    def test_no_duplicate_running_runs(self):
        run_a = pipeline.start_training()
        run_b = pipeline.start_training()
        self.assertEqual(run_a.pk, run_b.pk)

