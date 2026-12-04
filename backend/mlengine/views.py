"""API views for the ML engine (mounted under /api/ml/).

Read-only, demo-oriented endpoints matching the fleet API's style:
``PublicInDebugOrStaff`` permission, stable JSON, no client-side
business logic. Mutating endpoints are explicit POSTs (train, simulate,
rollback, agent decision) so the audit trail stays meaningful.
"""

from __future__ import annotations

from rest_framework import status
from rest_framework.generics import ListAPIView
from rest_framework.response import Response
from rest_framework.views import APIView

from fleetdata.models import DriverSnapshot
from fleetdata.permissions import PublicInDebugOrStaff

from mlengine.models import (
    AgentDecision,
    ModelVersion,
    SimulationRun,
    TrainingRun,
    TrainingRunStatus,
)
from mlengine.ml import features as feat
from mlengine.services import llm_agent, pipeline, simulation


def _run_payload(run: TrainingRun) -> dict:
    return {
        'id': run.pk,
        'status': run.status,
        'progress': run.progress,
        'stages': run.stages,
        'log': run.log,
        'metrics': {
            key: value for key, value in (run.metrics or {}).items()
            if key != 'roc_curve'
        },
        'roc_curve': (run.metrics or {}).get('roc_curve') or [],
        'error': run.error,
        'model_version_id': run.model_version_id,
        'started_at': run.started_at,
        'finished_at': run.finished_at,
    }


def _model_payload(mv: ModelVersion, detailed: bool = False) -> dict:
    payload = {
        'id': mv.pk,
        'name': mv.name,
        'version': mv.version,
        'algorithm': mv.algorithm,
        'status': mv.status,
        'trained_at': mv.trained_at,
        'created_at': mv.created_at,
        'parent_id': mv.parent_id,
        'metrics': {
            key: value for key, value in (mv.metrics or {}).items()
            if key != 'roc_curve'
        },
        'dataset_summary': mv.dataset_summary,
        'scored_drivers': len(mv.predictions or []),
    }
    if detailed:
        payload['roc_curve'] = (mv.metrics or {}).get('roc_curve') or []
        payload['feature_weights'] = mv.feature_weights
        payload['hyperparams'] = mv.hyperparams
        payload['confusion'] = (mv.metrics or {}).get('confusion')
    return payload


def _simulation_payload(run: SimulationRun, include_assignments: bool = False) -> dict:
    payload = {
        'id': run.pk,
        'label': run.label,
        'status': run.status,
        'policy': run.policy,
        'model_version_id': run.model_version_id,
        'created_at': run.created_at,
        'results': {
            key: value for key, value in (run.results or {}).items()
            if key != 'assignments'
        },
    }
    if include_assignments:
        payload['results']['assignments'] = (run.results or {}).get('assignments') or []
    return payload


class MLStatusView(APIView):
    """GET /api/ml/status/ — what the dashboard polls during the demo."""

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, *args, **kwargs):
        running = TrainingRun.objects.filter(
            status=TrainingRunStatus.RUNNING
        ).first()
        last_run = TrainingRun.objects.order_by('-started_at').first()
        active = ModelVersion.objects.filter(status='active').first()
        latest_sim = SimulationRun.objects.order_by('-created_at').first()
        recent_decisions = AgentDecision.objects.order_by('-created_at')[:8]
        return Response({
            'running': bool(running),
            'run': _run_payload(running) if running else None,
            'last_run': _run_payload(last_run) if last_run else None,
            'active_model': _model_payload(active) if active else None,
            'model_count': ModelVersion.objects.count(),
            'latest_simulation': (
                _simulation_payload(latest_sim) if latest_sim else None
            ),
            'agents': llm_agent.available_agents(),
            'agent_decisions': [
                {
                    'driver_id': d.driver_id,
                    'llm': d.llm_label or d.llm_id,
                    'model': d.model,
                    'offer': d.offer_name,
                    'cost': d.cost,
                    'value': d.value,
                    'guard_ok': d.guard_ok,
                    'simulated': d.simulated,
                    'reasoning': d.reasoning,
                    'total_tokens': d.total_tokens,
                    'prompt_tokens': d.prompt_tokens,
                    'completion_tokens': d.completion_tokens,
                    'latency_ms': d.latency_ms,
                    'created_at': d.created_at,
                }
                for d in recent_decisions
            ],
        })


class ModelListView(ListAPIView):
    """GET /api/ml/models/ — version history for the rollback panel."""

    permission_classes = [PublicInDebugOrStaff]

    def list(self, request, *args, **kwargs):
        versions = ModelVersion.objects.all().order_by('-version')
        active_qs = ModelVersion.objects.filter(status='active')
        return Response({
            'active': _model_payload(active_qs.first()) if active_qs else None,
            'versions': [_model_payload(mv, detailed=True) for mv in versions],
        })


class ModelRollbackView(APIView):
    """POST /api/ml/models/<id>/rollback/ — make that version active again.

    The previously active version is archived; the audit story lives in
    the ``status``/``parent`` chain, which the dashboard renders.
    """

    permission_classes = [PublicInDebugOrStaff]

    def post(self, request, version_id: int, *args, **kwargs):
        try:
            target = ModelVersion.objects.get(pk=version_id)
        except ModelVersion.DoesNotExist:
            return Response(
                {'detail': 'Model version not found.'},
                status=status.HTTP_404_NOT_FOUND,
            )
        previous = ModelVersion.objects.filter(status='active').first()
        if previous and previous.pk == target.pk:
            return Response({
                'detail': f'{target.name} v{target.version} is already active.',
                'model': _model_payload(target),
            })
        if previous:
            previous.status = 'archived'
            previous.save(update_fields=['status'])
        target.status = 'active'
        if previous:
            target.parent = previous
        target.save(update_fields=['status', 'parent'])
        return Response({
            'detail': (
                f'Rolled back to {target.name} v{target.version}'
                + (f' from v{previous.version}' if previous else '')
                + '.'
            ),
            'model': _model_payload(target),
        })


class ScoresView(APIView):
    """GET /api/ml/scores/ — per-driver churn probability from the
    active model (fallback: the latest version with predictions)."""

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, *args, **kwargs):
        model = (
            ModelVersion.objects.filter(status='active').first()
            or ModelVersion.objects.order_by('-version').first()
        )
        if not model:
            return Response({'model': None, 'scores': []})
        return Response({
            'model': _model_payload(model),
            'scores': model.predictions or [],
        })


class SimulateView(APIView):
    """POST /api/ml/simulate/ — run a campaign simulation.

    Body (all optional): ``{"target": "high"|"medium_and_high"|"all",
    "p_threshold": 0.35, "budget_cap": 0, "use_llm": false,
    "llm_id": "openai-gpt-4o-mini", "label": "..."}``
    """

    permission_classes = [PublicInDebugOrStaff]

    def post(self, request, *args, **kwargs):
        model = (
            ModelVersion.objects.filter(status='active').first()
            or ModelVersion.objects.order_by('-version').first()
        )
        if not model:
            return Response(
                {'detail': 'No trained model yet — POST /api/ml/train/ first.'},
                status=status.HTTP_409_CONFLICT,
            )
        documents = list(
            DriverSnapshot.objects.order_by('driver_id').values_list('data', flat=True)
        )
        body = request.data if isinstance(request.data, dict) else {}
        run = simulation.run_simulation(
            documents,
            model_version=model,
            policy=body,
            label=str(body.get('label') or ''),
        )
        return Response(
            _simulation_payload(run, include_assignments=True),
            status=status.HTTP_201_CREATED,
        )


class SimulationListView(ListAPIView):
    """GET /api/ml/simulations/ — history of simulated campaigns."""

    permission_classes = [PublicInDebugOrStaff]

    def list(self, request, *args, **kwargs):
        runs = SimulationRun.objects.all().order_by('-created_at')[:25]
        return Response({
            'simulations': [_simulation_payload(run) for run in runs],
        })


class DriverAuditView(APIView):
    """GET /api/ml/driver-audit/?driver_id=<dataset id> — the full trail.

    Every ML/LLM action recorded for one driver: the active model and
    this driver's score, every campaign simulation that targeted them
    (with policy and picked_by), and every LLM agent decision (with
    reasoning, guard verdict and token cost). This is what the mobile
    detail page renders as a complete breakdown.
    """

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, *args, **kwargs):
        try:
            driver_id = int(request.query_params.get('driver_id') or '')
        except ValueError:
            return Response(
                {'detail': 'driver_id (dataset id) is required.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        snapshot = DriverSnapshot.objects.filter(driver_id=driver_id).first()
        model = (
            ModelVersion.objects.filter(status='active').first()
            or ModelVersion.objects.order_by('-version').first()
        )
        score = next(
            (p for p in (model.predictions or [])
             if p.get('driver_id') == driver_id),
            None,
        ) if model else None
        actions = []
        for sim in SimulationRun.objects.order_by('-created_at')[:30]:
            assignment = next(
                (a for a in (sim.results or {}).get('assignments', [])
                 if a['driver_id'] == driver_id),
                None,
            )
            if not assignment:
                continue
            actions.append({
                'type': 'simulation',
                'at': sim.created_at,
                'sim_id': sim.pk,
                'status': sim.status,
                'label': sim.label,
                'policy': sim.policy,
                'p': assignment['p'],
                'offer_id': assignment['offer_id'],
                'offer_name': assignment['offer_name'],
                'cost': assignment['cost'],
                'value': assignment['value'],
                'picked_by': assignment.get('picked_by', 'rule'),
                'guard_ok': assignment.get('guard_ok'),
            })
        for decision in AgentDecision.objects.filter(driver_id=driver_id) \
                .order_by('-created_at'):
            actions.append({
                'type': 'agent',
                'at': decision.created_at,
                'agent_id': decision.llm_id,
                'agent': decision.llm_label or decision.llm_id,
                'model': decision.model,
                'offer_id': decision.offer_id,
                'offer_name': decision.offer_name,
                'cost': decision.cost,
                'value': decision.value,
                'picked_by': f'llm:{decision.llm_id}',
                'guard_ok': decision.guard_ok,
                'guard_notes': decision.guard_notes,
                'reasoning': decision.reasoning,
                'confidence': decision.confidence,
                'churn_probability': decision.churn_probability,
                'prompt_tokens': decision.prompt_tokens,
                'completion_tokens': decision.completion_tokens,
                'total_tokens': decision.total_tokens,
                'latency_ms': decision.latency_ms,
                'simulated': decision.simulated,
            })
        actions.sort(key=lambda a: a['at'], reverse=True)
        return Response({
            'driver_id': driver_id,
            'driver': {
                'city': (snapshot.data or {}).get('city') if snapshot else None,
                'segment': (snapshot.data or {}).get('seg') if snapshot else None,
                'rides_last_30': (snapshot.data or {}).get('r30') if snapshot else None,
                'days_idle': (snapshot.data or {}).get('last') if snapshot else None,
                'net_30d': (snapshot.data or {}).get('net') if snapshot else None,
            },
            'model': {
                'name': model.name if model else None,
                'version': model.version if model else None,
                'auc': (model.metrics or {}).get('auc') if model else None,
                'threshold': (model.hyperparams or {}).get('operating_threshold') if model else None,
            } if model else None,
            'score': score,
            'actions': actions,
        })


class FleetOffersView(APIView):
    """GET /api/ml/fleet-offers/ — the ML-chosen offer for every driver.

    Reads the latest non-rolled-back simulation so mobile clients (the
    Flutter driver app) can search and display offers against the live
    database without scraping the dashboard.
    """

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, *args, **kwargs):
        sim = SimulationRun.objects.exclude(status='rolled_back') \
            .order_by('-created_at').first()
        if not sim:
            return Response({
                'sim_id': None,
                'model_version': None,
                'generated_at': None,
                'offers': [],
            })
        offers = [
            {
                'driver_id': a['driver_id'],
                'p': a['p'],
                'offer_id': a['offer_id'],
                'offer_name': a['offer_name'],
                'cost': a['cost'],
                'value': a['value'],
                'picked_by': a.get('picked_by', 'rule'),
                'sim_id': sim.pk,
            }
            for a in (sim.results or {}).get('assignments', [])
        ]
        return Response({
            'sim_id': sim.pk,
            'model_version': sim.model_version_id,
            'generated_at': sim.created_at,
            'offers': offers,
        })


class SimulationDetailView(APIView):
    """GET /api/ml/simulations/<id>/ — one run including its assignments."""

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, run_id: int, *args, **kwargs):
        try:
            run = SimulationRun.objects.get(pk=run_id)
        except SimulationRun.DoesNotExist:
            return Response(
                {'detail': 'Simulation not found.'},
                status=status.HTTP_404_NOT_FOUND,
            )
        return Response(_simulation_payload(run, include_assignments=True))


class SimulationRollbackView(APIView):
    """POST /api/ml/simulations/<id>/rollback/ — record the undo.

    The dashboard also restores its own decision checkpoint made when
    the campaign was applied.
    """

    permission_classes = [PublicInDebugOrStaff]

    def post(self, request, run_id: int, *args, **kwargs):
        try:
            run = simulation.rollback_simulation(run_id)
        except SimulationRun.DoesNotExist:
            return Response(
                {'detail': 'Simulation not found.'},
                status=status.HTTP_404_NOT_FOUND,
            )
        return Response({
            'detail': f'Simulation #{run.pk} rolled back.',
            'simulation': _simulation_payload(run, include_assignments=True),
        })


class AgentsView(APIView):
    """GET /api/ml/agents/ — the selectable LLM offer-drivers."""

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, *args, **kwargs):
        return Response({'agents': llm_agent.available_agents()})


class AgentSelectOfferView(APIView):
    """POST /api/ml/agent/select-offer/ — one LLM offer decision.

    Body: ``{"driver_id": 9000002, "llm": "openai-gpt-4o-mini"}``.
    The provider only receives the privacy-safe brief; the answer must
    pass the business guard.
    """

    permission_classes = [PublicInDebugOrStaff]

    def post(self, request, *args, **kwargs):
        data = request.data if isinstance(request.data, dict) else {}
        driver_id = data.get('driver_id')
        llm_id = str(data.get('llm') or 'local-rules')
        if driver_id in (None, ''):
            return Response(
                {'detail': 'driver_id is required.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        try:
            snapshot = DriverSnapshot.objects.get(driver_id=int(driver_id))
        except (DriverSnapshot.DoesNotExist, TypeError, ValueError):
            return Response(
                {'detail': f'Driver {driver_id} not found.'},
                status=status.HTTP_404_NOT_FOUND,
            )
        doc = snapshot.data or {}
        p = data.get('churn_probability')
        if p is None:
            model = (
                ModelVersion.objects.filter(status='active').first()
                or ModelVersion.objects.order_by('-version').first()
            )
            p = next(
                (
                    pred['p'] for pred in ((model.predictions if model else None) or [])
                    if pred.get('driver_id') == doc.get('id')
                ),
                None,
            )
        if p is None:
            # No model yet: fall back to the dataset's own score so the
            # demo button works before the first training run.
            p = (float(doc.get('score') or 0)) / 100
        decision = llm_agent.select_offer(doc, float(p), llm_id=llm_id)
        decision['driver_id'] = doc.get('id')
        return Response(decision)


class FeaturePreviewView(APIView):
    """GET /api/ml/features/ — the engineered feature set and one
    worked example, for the explainability part of the demo."""

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, *args, **kwargs):
        snapshot = DriverSnapshot.objects.order_by('driver_id').first()
        example = None
        if snapshot:
            built = feat.build_feature_row(snapshot.data or {})
            if built:
                segment_value, numeric_values = built
                example = dict(zip(
                    feat.feature_names(),
                    feat.row_to_vector(segment_value, numeric_values),
                ))
        return Response({
            'feature_names': feat.feature_names(),
            'segment_columns': feat.SEGMENT_COLUMNS,
            'numeric_features': feat.NUMERIC_FEATURES,
            'leakage_exclusions': [
                'score', 'risk', 'last', 'to14', 'fun', 'cost',
                'recommended_action',
            ],
            'label_definition': '1 = 14+ days without a completed trip',
            'example_driver': {
                'driver_id': snapshot.driver_id if snapshot else None,
                'features': example,
            },
        })


class TrainView(APIView):
    """POST /api/ml/train/ — start (or rejoin) a pipeline run."""

    permission_classes = [PublicInDebugOrStaff]

    def post(self, request, *args, **kwargs):
        run = pipeline.start_training()
        return Response(_run_payload(run), status=status.HTTP_202_ACCEPTED)
