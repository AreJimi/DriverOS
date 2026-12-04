"""Versioned API views (SKILL.md section 5.2).

Driver-facing endpoints derive the Driver from the authenticated user
(``request.user.driver_profile``); no client-supplied driver IDs.
Staff endpoints require ``is_staff``. All list endpoints paginate.
"""

from __future__ import annotations

import datetime as dt

from django.core.exceptions import PermissionDenied
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView

from mlengine.models import AgentDecision, SimulationRun

from driveros.models import (
    AIRecommendation,
    ChurnSignal,
    Driver,
    DriverLifecycleEvent,
    DriverNeed,
    DriverOffer,
    DriverPartnership,
    DriverSegmentAssignment,
    Incentive,
    IncentiveProgress,
    OfferEventType,
    OfferStatus,
    RecommendationFeedback,
    RecommendationStatus,
    RecommendationType,
    Trip,
    TripState,
)
from django.db.models.fields.json import KeyTextTransform
from fleetdata.models import DriverSnapshot
from driveros.permissions import IsDriverOrStaff, IsStaffRole
from driveros.serializers import (
    ActivitySummarySerializer,
    AIRecommendationSerializer,
    ChurnSignalSerializer,
    DriverLifecycleEventSerializer,
    DriverNeedSerializer,
    DriverOfferSerializer,
    DriverPartnershipSerializer,
    DriverProfileSerializer,
    DriverSegmentAssignmentSerializer,
    EarningsSummarySerializer,
    IncentivePayoutSerializer,
    IncentiveProgressSerializer,
    RecommendationFeedbackSerializer,
    TripSerializer,
)
from driveros.services import churn as churn_service
from driveros.services import incentives as incentive_service
from driveros.services import metrics as metrics_service
from driveros.services import segments as segment_service
from fleetdata.services import (
    activity_summary_from_snapshot,
    churn_status_from_snapshot,
    earnings_summary_from_snapshot,
    is_default_trailing_window,
    profile_overrides,
    snapshot_for_driver,
)


def _driver_for(request) -> Driver:
    """Resolve the driver a request acts on.

    - A **driver** resolves to their own profile (never to another
      driver, and never to a client-supplied ID).
    - A **staff** member must name the driver they are inspecting via
      the ``driver_ref`` query parameter. A staff request without it
      is rejected, so staff can never bulk-read arbitrary drivers by
      omission.

    Returns 404 when the referenced driver does not exist.
    """
    if request.user.is_staff:
        driver_ref = request.query_params.get('driver_ref')
        if not driver_ref:
            raise PermissionDenied(
                'Staff requests must name the driver with ?driver_ref=<ref>.'
            )
        return get_object_or_404(Driver, driver_ref=driver_ref)
    return get_object_or_404(Driver, user=request.user)


def _require_driver_actor(request) -> None:
    """Reject staff on driver-reported mutations.

    Staff may inspect a driver's data, but actions that are *reported by
    the driver* (submitting a need, an offer-view event, feedback) must
    come from that driver, so the source of the record stays truthful.
    """
    if request.user.is_staff:
        raise PermissionDenied(
            'Only the driver can perform this action.'
        )


def _parse_period(request) -> tuple[dt.date, dt.date]:
    """Parse ?start=&end= local dates with sane defaults (last 30 days)."""
    today = timezone.localdate()
    end = request.query_params.get('end')
    start = request.query_params.get('start')
    try:
        end = dt.date.fromisoformat(end) if end else today
        start = dt.date.fromisoformat(start) if start else end - dt.timedelta(days=29)
    except ValueError:
        return end - dt.timedelta(days=29), end
    if start > end:
        start, end = end, start
    return start, end


class StaffDriversView(APIView):
    """Staff-only directory of drivers for the mobile inspection picker.

    Staff reads on the driver-facing endpoints must name the driver with
    ``?driver_ref=...`` — this endpoint is how staff **discover** valid
    refs in the mobile app. It is read-only and exposes the least
    identifying fields only (reference, city, account/activity status);
    never contact details or earnings.
    """

    permission_classes = [IsAuthenticated, IsStaffRole]

    def get(self, request, *args, **kwargs):
        drivers = list(Driver.objects.order_by('driver_ref'))
        # Flag lookups in bulk — one query each instead of per-driver.
        offer_driver_ids = set(
            DriverOffer.objects.values_list('driver_id', flat=True)
        )
        growth_driver_ids = set(
            AIRecommendation.objects.filter(
                recommendation_type=RecommendationType.GROWTH_PLAN,
            )
            .exclude(status=RecommendationStatus.EXPIRED)
            .values_list('driver_id', flat=True)
        )
        # Driver net earnings (30d) live on the imported dataset snapshot;
        # extract the value in SQL rather than loading every document.
        snapshot_nets = dict(
            DriverSnapshot.objects.annotate(
                net=KeyTextTransform('net', 'data'),
            ).values_list('driver_id', 'net')
        )
        # --- ML engine layer: churn-model offers + LLM agent decisions ---
        # Joined by the driver's management-dataset snapshot id, so the
        # mobile picker can search and display the same ML data the
        # dashboard simulator and agent panel work with.
        sim = SimulationRun.objects.exclude(status='rolled_back') \
            .order_by('-created_at').first()
        ml_by_dataset = {}
        if sim:
            for assignment in (sim.results or {}).get('assignments', []):
                ml_by_dataset[assignment['driver_id']] = assignment
        llm_by_dataset = {}
        recent_decisions = AgentDecision.objects.order_by('-created_at')[:500]
        for decision in recent_decisions:
            llm_by_dataset.setdefault(decision.driver_id, decision)
        results = []
        for driver in drivers:
            dataset_id = (driver.source_ids or {}).get('management_dataset')
            net = snapshot_nets.get(dataset_id) if dataset_id is not None else None
            ml_assignment = (
                ml_by_dataset.get(dataset_id) if dataset_id is not None else None
            )
            ml_p = ml_assignment['p'] if ml_assignment else None
            decision = (
                llm_by_dataset.get(dataset_id) if dataset_id is not None else None
            )
            results.append({
                'driver_ref': driver.driver_ref,
                'city': driver.city,
                'account_status': driver.account_status,
                'activity_status': driver.activity_status,
                # Picker helpers: whether the driver can actually be
                # inspected with a linked login, and where the row came
                # from (the imported management dataset or demo seed).
                'has_login': driver.user_id is not None,
                'source': 'dataset' if dataset_id is not None else 'demo',
                # Dataset snapshot id so mobile clients can open the
                # per-driver ML/LLM audit trail (GET /api/ml/driver-audit/).
                'dataset_id': dataset_id,
                # "Has an incentive plan" / "has a growth plan" flags,
                # plus the driver's net earnings (30d, Toman).
                'has_incentive': driver.pk in offer_driver_ids,
                'has_growth': driver.pk in growth_driver_ids,
                'net_earnings_30d': int(net) if net is not None else None,
                # ML churn model + LLM agent layer (null when the driver
                # is not in the latest campaign simulation).
                'ml': {
                    'p': ml_p,
                    'band': ('High' if ml_p >= 0.6
                             else 'Medium' if ml_p >= 0.35 else 'Low'),
                    'offer_id': ml_assignment['offer_id'],
                    'offer_name': ml_assignment['offer_name'],
                    'cost': ml_assignment['cost'],
                    'value': ml_assignment['value'],
                    'picked_by': ml_assignment.get('picked_by', 'rule'),
                } if ml_assignment else None,
                'llm': {
                    'agent': decision.llm_label or decision.llm_id,
                    'offer': decision.offer_name,
                    'cost': decision.cost,
                    'guard_ok': decision.guard_ok,
                    'simulated': decision.simulated,
                    'total_tokens': decision.total_tokens,
                } if decision else None,
            })
        return Response({'count': len(results), 'results': results})


class DriverMeViewSet(viewsets.GenericViewSet, mixins.RetrieveModelMixin):
    """Driver profile and partnership history (driver-facing).

    Staff may inspect a driver by passing ``?driver_ref=...``.
    """

    permission_classes = [IsAuthenticated, IsDriverOrStaff]
    serializer_class = DriverProfileSerializer

    def list(self, request, *args, **kwargs):
        driver = _driver_for(request)
        data = self.get_serializer(driver).data
        # Dataset-linked drivers (driver_ref = dataset id) surface the
        # imported dataset's city on top of the bare demo profile row.
        snapshot = snapshot_for_driver(driver)
        if snapshot is not None:
            data.update(profile_overrides(snapshot))
        return Response(data)

    def retrieve(self, request, *args, **kwargs):
        return self.list(request, *args, **kwargs)

    @action(detail=False, methods=['get'])
    def partnership_history(self, request):
        driver = _driver_for(request)
        qs = DriverPartnership.objects.filter(driver=driver)
        return Response(DriverPartnershipSerializer(qs, many=True).data)

    @action(detail=False, methods=['patch'])
    def preferences(self, request):
        """Update notification preferences and locale (correctable).

        Driver-only: a staff member inspecting a driver must not be
        able to rewrite that driver's settings.
        """
        _require_driver_actor(request)
        driver = _driver_for(request)
        allowed = {'preferred_locale', 'time_zone', 'notification_preferences'}
        for field in allowed:
            if field in request.data:
                setattr(driver, field, request.data[field])
        driver.save(update_fields=[f for f in allowed if f in request.data] + ['updated_at'])
        return Response(self.get_serializer(driver).data)


class DriverActivityViewSet(viewsets.GenericViewSet):
    """Activity summaries and trip history (driver-facing)."""

    permission_classes = [IsAuthenticated, IsDriverOrStaff]

    @action(detail=False, methods=['get'])
    def summary(self, request):
        driver = _driver_for(request)
        start, end = _parse_period(request)
        snapshot = snapshot_for_driver(driver)
        if snapshot is not None and is_default_trailing_window(
            start, end, timezone.localdate()
        ):
            # Dataset-linked driver: serve the imported dataset's own
            # last-30-days window (custom periods stay relational).
            summary = activity_summary_from_snapshot(snapshot, start, end)
        else:
            summary = metrics_service.activity_summary(driver, start, end)
        return Response(ActivitySummarySerializer(summary.__dict__).data)

    @action(detail=False, methods=['get'])
    def trips(self, request):
        driver = _driver_for(request)
        start, end = _parse_period(request)
        state = request.query_params.get('state')
        qs = Trip.objects.filter(
            driver=driver, local_trip_date__gte=start, local_trip_date__lte=end
        )
        if state:
            qs = qs.filter(state=state)
        page = self.paginate_queryset(qs)
        serializer = TripSerializer(page if page is not None else qs, many=True)
        return (
            self.get_paginated_response(serializer.data)
            if page is not None
            else Response(serializer.data)
        )


class DriverEarningsViewSet(viewsets.GenericViewSet):
    """Earnings and operating-cost summaries (driver-facing)."""

    permission_classes = [IsAuthenticated, IsDriverOrStaff]

    @action(detail=False, methods=['get'])
    def summary(self, request):
        driver = _driver_for(request)
        start, end = _parse_period(request)
        currency = request.query_params.get('currency', 'IRR')
        snapshot = snapshot_for_driver(driver)
        if snapshot is not None and is_default_trailing_window(
            start, end, timezone.localdate()
        ):
            # Dataset-linked driver: the imported dataset is denominated
            # in Toman, so the snapshot carries its own currency (IRT).
            summary = earnings_summary_from_snapshot(snapshot, start, end)
        else:
            summary = metrics_service.earnings_summary(driver, start, end, currency)
        return Response(EarningsSummarySerializer(summary.__dict__).data)


class DriverSegmentViewSet(viewsets.GenericViewSet):
    """Segment assignment and lifecycle/churn status (driver-facing)."""

    permission_classes = [IsAuthenticated, IsDriverOrStaff]

    @action(detail=False, methods=['get'])
    def current(self, request):
        driver = _driver_for(request)
        assignment = segment_service.assign_segment(driver)
        return Response(DriverSegmentAssignmentSerializer(assignment).data)

    @action(detail=False, methods=['get'])
    def churn_status(self, request):
        driver = _driver_for(request)
        snapshot = snapshot_for_driver(driver)
        if snapshot is not None:
            # Dataset-linked driver: the dataset's own churn status.
            return Response(churn_status_from_snapshot(snapshot))
        evaluation = churn_service.evaluate_churn_state(driver)
        latest = (
            ChurnSignal.objects.filter(driver=driver).order_by('-evaluated_at').first()
        )
        payload = {
            'state': evaluation.state,
            'days_since_last_trip': evaluation.days_since_last_trip,
            'threshold_days': evaluation.threshold_days,
            'warning_days': evaluation.warning_days,
            'evidence': evaluation.evidence,
            'rule_version': churn_service.RULE_VERSION,
            'last_signal': ChurnSignalSerializer(latest).data if latest else None,
        }
        return Response(payload)

    @action(detail=False, methods=['get'])
    def history(self, request):
        driver = _driver_for(request)
        qs = DriverLifecycleEvent.objects.filter(driver=driver)
        return Response(DriverLifecycleEventSerializer(qs, many=True).data)


class DriverIncentiveViewSet(viewsets.GenericViewSet):
    """Eligible offers, detail, progress, and exposure events."""

    permission_classes = [IsAuthenticated, IsDriverOrStaff]
    throttle_scope = 'driver_api'

    @action(detail=False, methods=['get'])
    def offers(self, request):
        driver = _driver_for(request)
        qs = DriverOffer.objects.filter(driver=driver).select_related('incentive')
        page = self.paginate_queryset(qs)
        serializer = DriverOfferSerializer(page if page is not None else qs, many=True)
        return (
            self.get_paginated_response(serializer.data)
            if page is not None
            else Response(serializer.data)
        )

    @action(detail=False, methods=['get'])
    def catalog(self, request):
        """Live incentives applicable to the driver's market."""
        driver = _driver_for(request)
        now = timezone.now()
        qs = Incentive.objects.filter(
            status=Incentive.StatusChoices.LIVE,
            starts_at__lte=now,
            expires_at__gte=now,
        )
        qs = [i for i in qs if not i.markets or driver.city in i.markets]
        from driveros.serializers import IncentiveSerializer

        return Response(IncentiveSerializer(qs, many=True).data)

    @action(detail=True, methods=['get'])
    def progress(self, request, pk=None):
        driver = _driver_for(request)
        offer = get_object_or_404(DriverOffer, pk=pk, driver=driver)
        progress = getattr(offer, 'progress', None)
        if progress is None:
            return Response(
                {'detail': 'Progress not yet available for this offer.'},
                status=status.HTTP_404_NOT_FOUND,
            )
        return Response(IncentiveProgressSerializer(progress).data)

    @action(detail=True, methods=['post'])
    def events(self, request, pk=None):
        """Ingest exposure events (viewed/accepted) with dedup keys."""
        _require_driver_actor(request)
        driver = _driver_for(request)
        offer = get_object_or_404(DriverOffer, pk=pk, driver=driver)
        event_type = request.data.get('event_type')
        if event_type not in (OfferEventType.VIEWED, OfferEventType.ACCEPTED):
            return Response(
                {'detail': 'Only viewed/accepted events are accepted from clients.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        occurred_at = timezone.now()
        event, created = incentive_service.record_offer_event(
            offer,
            event_type,
            occurred_at,
            source='mobile_app',
            dedup_key=request.data.get('dedup_key'),
        )
        if not created:
            return Response(
                {'detail': 'Duplicate event ignored.'}, status=status.HTTP_200_OK
            )
        return Response({'detail': 'Event recorded.'}, status=status.HTTP_201_CREATED)


class DriverRecommendationViewSet(
    viewsets.GenericViewSet, mixins.ListModelMixin
):
    """Personalized daily actions and growth plans (driver-facing)."""

    permission_classes = [IsAuthenticated, IsDriverOrStaff]
    serializer_class = AIRecommendationSerializer

    def get_queryset(self):
        driver = _driver_for(self.request)
        qs = AIRecommendation.objects.filter(driver=driver).exclude(
            status=RecommendationStatus.EXPIRED
        )
        rec_type = self.request.query_params.get('type')
        if rec_type:
            qs = qs.filter(recommendation_type=rec_type)
        return qs

    @action(detail=True, methods=['post'])
    def feedback(self, request, pk=None):
        _require_driver_actor(request)
        driver = _driver_for(request)
        rec = get_object_or_404(AIRecommendation, pk=pk, driver=driver)
        serializer = RecommendationFeedbackSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        RecommendationFeedback.objects.create(
            recommendation=rec,
            is_useful=serializer.validated_data['is_useful'],
            comment=serializer.validated_data.get('comment', ''),
            submitted_by=request.user,
        )
        if not serializer.validated_data['is_useful']:
            rec.status = RecommendationStatus.DISMISSED
            rec.save(update_fields=['status'])
        return Response({'detail': 'Feedback recorded.'}, status=status.HTTP_201_CREATED)


class DriverNeedViewSet(
    viewsets.GenericViewSet,
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
):
    """Driver needs: list own, submit new (driver-reported)."""

    permission_classes = [IsAuthenticated, IsDriverOrStaff]
    serializer_class = DriverNeedSerializer

    def get_queryset(self):
        return DriverNeed.objects.filter(driver=_driver_for(self.request))

    def perform_create(self, serializer):
        _require_driver_actor(self.request)
        driver = _driver_for(self.request)
        serializer.save(
            driver=driver,
            source_type=DriverNeed.SourceTypeChoices.DRIVER_REPORTED,
            observed_at=timezone.now(),
        )


class StaffIncentiveViewSet(viewsets.GenericViewSet):
    """Internal incentive management (staff-only)."""

    permission_classes = [IsAuthenticated, IsStaffRole]

    @action(detail=True, methods=['post'])
    def evaluate_eligibility(self, request, pk=None):
        incentive = get_object_or_404(Incentive, pk=pk)
        driver_ref = request.data.get('driver_ref')
        driver = get_object_or_404(Driver, driver_ref=driver_ref)
        record = incentive_service.evaluate_eligibility(driver, incentive)
        return Response(
            {
                'outcome': record.outcome,
                'reasons': record.reasons,
                'rule_version': record.rule_version,
                'input_snapshot': record.input_snapshot,
            }
        )

    @action(detail=True, methods=['post'])
    def create_offer(self, request, pk=None):
        incentive = get_object_or_404(Incentive, pk=pk)
        driver_ref = request.data.get('driver_ref')
        driver = get_object_or_404(Driver, driver_ref=driver_ref)
        offer, reason = incentive_service.create_offer(driver, incentive)
        if offer is None:
            return Response({'detail': reason}, status=status.HTTP_409_CONFLICT)
        return Response(DriverOfferSerializer(offer).data, status=status.HTTP_201_CREATED)

    @action(detail=True, methods=['post'])
    def approve_payout(self, request, pk=None):
        """Approve a payout for a completed offer (human approval)."""
        offer = get_object_or_404(DriverOffer, pk=pk)
        amount = request.data.get('amount')
        if amount is None:
            return Response(
                {'detail': 'amount is required.'}, status=status.HTTP_400_BAD_REQUEST
            )
        payout, reason = incentive_service.approve_payout(
            offer, amount, approved_by=request.user
        )
        if payout is None:
            return Response({'detail': reason}, status=status.HTTP_409_CONFLICT)
        return Response(IncentivePayoutSerializer(payout).data, status=status.HTTP_201_CREATED)
