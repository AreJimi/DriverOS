"""Read-only API for the imported management dataset."""

from rest_framework import generics
from rest_framework.pagination import PageNumberPagination
from rest_framework.response import Response
from rest_framework.views import APIView

from .models import DriverSnapshot
from .permissions import PublicInDebugOrStaff
from .serializers import DriverSnapshotSerializer, SnapshotCatalogSerializer


class LargePagination(PageNumberPagination):
    """One page is enough for the whole 1,000-driver sample, so the
    presentation dashboard can render without paging logic."""

    page_size = 2000
    page_size_query_param = 'limit'
    max_page_size = 5000


def _main_need(d: dict) -> str | None:
    """The driver's main need, computed exactly like the dashboard does.

    The most severe recent pain point wins (high > medium > low, then the
    most recent one); without recorded pains the recorded churn reason is
    used, mirroring ``prep()`` in the operations dashboard so both
    surfaces agree on what an offer should answer.
    """
    severity = {'high': 3, 'medium': 2, 'low': 1}

    def sort_key(pain):
        # pain: [key, severity, source, date]
        sev = severity.get(str(pain[1]).lower(), 0) if len(pain) > 1 else 0
        date = str(pain[3]) if len(pain) > 3 and pain[3] is not None else ''
        return (sev, date)

    pains = sorted((p for p in (d.get('pain') or []) if p), key=sort_key, reverse=True)
    if pains:
        return pains[0][0]
    why = d.get('why') or []
    return why[0][0] if why and why[0] else None


def _catalog(snapshot: DriverSnapshot) -> dict:
    d = snapshot.data or {}
    return {
        'driver_id': snapshot.driver_id,
        'city': d.get('city'),
        'risk': d.get('risk'),
        'churn_state': d.get('cs'),
        'activity_stage': d.get('st'),
        'score': d.get('score'),
        'days_since_last_trip': d.get('last'),
        'segment': d.get('seg'),
        # Fields the client list can filter and sort on without pulling
        # every full document.
        'main_need': _main_need(d),
        'rides_last_30d': d.get('r30'),
        'prev_rides_30d': d.get('rp30'),
        'commission_monthly': d.get('comm'),
        'days_to_churn_line': d.get('to14'),
        'data_quality': d.get('dq'),
        'source_file': snapshot.source_file,
        'imported_at': snapshot.imported_at,
    }


# Whitelisted ``?ordering=`` keys → model lookups (prefix "-" for desc).
ORDERING_FIELDS = {
    'driver_id': 'driver_id',
    'score': 'data__score',
    'days_since_last_trip': 'data__last',
    'commission_monthly': 'data__comm',
    'rides_last_30d': 'data__r30',
}


class SnapshotListView(generics.ListAPIView):
    """GET /api/fleet/snapshots/ — the full catalog (small summary fields).

    Paginated (default page size 2,000); pass ``?limit=`` to adjust.
    """

    permission_classes = [PublicInDebugOrStaff]
    pagination_class = LargePagination
    serializer_class = DriverSnapshotSerializer

    def get_queryset(self):
        qs = DriverSnapshot.objects.all().order_by('driver_id')
        city = self.request.query_params.get('city')
        if city:
            qs = qs.filter(data__city__iexact=city)
        risk = self.request.query_params.get('risk')
        if risk:
            qs = qs.filter(data__risk__iexact=risk)
        churn_state = self.request.query_params.get('churn_state')
        if churn_state:
            qs = qs.filter(data__cs__iexact=churn_state)
        segment = self.request.query_params.get('segment')
        if segment:
            qs = qs.filter(data__seg__iexact=segment)
        min_score = self.request.query_params.get('min_score')
        if min_score is not None:
            try:
                qs = qs.filter(data__score__gte=int(min_score))
            except ValueError:
                pass
        max_days_idle = self.request.query_params.get('max_days_idle')
        if max_days_idle is not None:
            try:
                qs = qs.filter(data__last__lte=int(max_days_idle))
            except ValueError:
                pass
        ordering = self.request.query_params.get('ordering')
        if ordering:
            field = ORDERING_FIELDS.get(ordering.lstrip('-'))
            if field:
                qs = qs.order_by(('-' if ordering.startswith('-') else '') + field)
        return qs

    def list(self, request, *args, **kwargs):
        queryset = self.filter_queryset(self.get_queryset())
        page = self.paginate_queryset(queryset)
        items = page if page is not None else queryset
        if request.query_params.get('full'):
            # Full dataset documents for clients that render everything
            # client-side (the presentation dashboard).
            data = self.get_serializer(items, many=True).data
        else:
            data = [_catalog(s) for s in items]
        return self.get_paginated_response(data) if page is not None else Response(data)


class SnapshotDetailView(generics.RetrieveAPIView):
    """GET /api/fleet/snapshots/<driver_id>/ — one full dataset document."""

    permission_classes = [PublicInDebugOrStaff]
    serializer_class = DriverSnapshotSerializer
    lookup_field = 'driver_id'
    lookup_url_kwarg = 'driver_id'

    def get_queryset(self):
        return DriverSnapshot.objects.all()


class SnapshotStatsView(APIView):
    """GET /api/fleet/stats/ — dataset health at a glance."""

    permission_classes = [PublicInDebugOrStaff]

    def get(self, request, *args, **kwargs):
        from django.db.models import Count, Max, Min

        agg = DriverSnapshot.objects.aggregate(
            drivers=Count('pk'),
            min_id=Min('driver_id'),
            max_id=Max('driver_id'),
        )
        latest = (
            DriverSnapshot.objects.order_by('-imported_at')
            .values_list('imported_at', 'source_file')
            .first()
        )
        imported_at, source_file = latest if latest else (None, None)
        return Response({
            'drivers': agg['drivers'] or 0,
            'min_driver_id': agg['min_id'],
            'max_driver_id': agg['max_id'],
            'source_file': source_file,
            'imported_at': imported_at,
        })