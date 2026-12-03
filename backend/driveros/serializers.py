"""API serializers (SKILL.md section 5.2).

Driver-facing serializers exclude internal analytical fields; internal
fields are exposed only through staff serializers.
"""

from rest_framework import serializers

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
    IncentivePayout,
    IncentiveProgress,
    OperatingCost,
    Trip,
)


class DriverProfileSerializer(serializers.ModelSerializer):
    partnership_start = serializers.DateField(read_only=True)

    class Meta:
        model = Driver
        fields = [
            'driver_ref', 'city', 'service_region', 'activated_at',
            'account_status', 'activity_status', 'preferred_locale',
            'time_zone', 'notification_preferences', 'partnership_start',
        ]
        read_only_fields = fields


class DriverPartnershipSerializer(serializers.ModelSerializer):
    class Meta:
        model = DriverPartnership
        fields = ['event_type', 'effective_date', 'notes', 'created_at']
        read_only_fields = fields


class TripSerializer(serializers.ModelSerializer):
    class Meta:
        model = Trip
        fields = [
            'source_trip_id', 'state', 'local_trip_date', 'completed_at',
            'distance_km', 'duration_minutes',
        ]
        read_only_fields = fields


class DriverSegmentAssignmentSerializer(serializers.ModelSerializer):
    segment_rule = serializers.CharField(source='rule.name', read_only=True)
    rule_version = serializers.IntegerField(source='rule.version', read_only=True)

    class Meta:
        model = DriverSegmentAssignment
        fields = [
            'segment', 'segment_rule', 'rule_version', 'effective_date',
            'evaluated_at', 'evidence', 'confidence',
        ]
        read_only_fields = fields


class ChurnSignalSerializer(serializers.ModelSerializer):
    class Meta:
        model = ChurnSignal
        fields = [
            'state', 'evaluated_at', 'days_since_last_trip',
            'threshold_days', 'warning_days', 'evidence', 'rule_version',
        ]
        read_only_fields = fields


class DriverLifecycleEventSerializer(serializers.ModelSerializer):
    class Meta:
        model = DriverLifecycleEvent
        fields = ['event_type', 'occurred_at', 'trigger', 'created_at']
        read_only_fields = fields


class EarningsSummarySerializer(serializers.Serializer):
    """Computed earnings summary with data-quality metadata."""

    period_start = serializers.DateField()
    period_end = serializers.DateField()
    currency = serializers.CharField()
    gross_fares = serializers.DecimalField(max_digits=18, decimal_places=2, allow_null=True)
    commissions = serializers.DecimalField(max_digits=18, decimal_places=2, allow_null=True)
    other_deductions = serializers.DecimalField(max_digits=18, decimal_places=2, allow_null=True)
    bonuses = serializers.DecimalField(max_digits=18, decimal_places=2, allow_null=True)
    fuel_cost = serializers.DecimalField(max_digits=18, decimal_places=2, allow_null=True)
    maintenance_cost = serializers.DecimalField(max_digits=18, decimal_places=2, allow_null=True)
    estimated_driver_net = serializers.DecimalField(max_digits=18, decimal_places=2, allow_null=True)
    is_estimated = serializers.BooleanField()
    has_missing_components = serializers.BooleanField()


class ActivitySummarySerializer(serializers.Serializer):
    """Computed activity summary; nulls mean not reported."""

    period_start = serializers.DateField()
    period_end = serializers.DateField()
    completed_trips = serializers.IntegerField()
    active_days = serializers.IntegerField()
    last_trip_date = serializers.DateField(allow_null=True)
    days_since_last_trip = serializers.IntegerField(allow_null=True)
    online_minutes = serializers.IntegerField(allow_null=True)
    distance_km = serializers.DecimalField(max_digits=10, decimal_places=3, allow_null=True)
    has_missing_components = serializers.BooleanField()


class OperatingCostSerializer(serializers.ModelSerializer):
    class Meta:
        model = OperatingCost
        fields = [
            'cost_type', 'period_start', 'period_end', 'currency',
            'amount', 'is_estimated', 'estimation_method',
        ]
        read_only_fields = fields


class IncentiveSerializer(serializers.ModelSerializer):
    """Driver-facing incentive fields; internal economics excluded."""

    class Meta:
        model = Incentive
        fields = [
            'code', 'title', 'description', 'qualifying_criteria',
            'target_metric', 'target_value', 'measurement_window_days',
            'starts_at', 'deadline_at', 'expires_at', 'payout_rule',
            'payout_cap', 'currency', 'status',
        ]
        read_only_fields = fields


class DriverOfferSerializer(serializers.ModelSerializer):
    incentive = IncentiveSerializer(read_only=True)

    class Meta:
        model = DriverOffer
        fields = [
            'id', 'incentive', 'status', 'assigned_at', 'sent_at',
            'viewed_at', 'accepted_at', 'completed_at', 'closed_at',
        ]
        read_only_fields = fields


class IncentiveProgressSerializer(serializers.ModelSerializer):
    class Meta:
        model = IncentiveProgress
        fields = ['current_value', 'target_value', 'last_updated_at']
        read_only_fields = fields


class IncentivePayoutSerializer(serializers.ModelSerializer):
    class Meta:
        model = IncentivePayout
        fields = ['amount', 'currency', 'status', 'paid_at']
        read_only_fields = fields


class DriverNeedSerializer(serializers.ModelSerializer):
    class Meta:
        model = DriverNeed
        fields = [
            'id', 'category', 'description', 'source_type',
            'observed_at', 'status', 'confidence',
        ]
        read_only_fields = ['id', 'source_type', 'observed_at', 'confidence']


class AIRecommendationSerializer(serializers.ModelSerializer):
    """Explainable recommendation with evidence and freshness."""

    class Meta:
        model = AIRecommendation
        fields = [
            'id', 'recommendation_type', 'action', 'evidence',
            'evidence_window_days', 'data_freshness', 'confidence',
            'model_version', 'expected_benefit', 'potential_cost',
            'status', 'created_at', 'expires_at',
        ]
        read_only_fields = fields


class RecommendationFeedbackSerializer(serializers.Serializer):
    is_useful = serializers.BooleanField()
    comment = serializers.CharField(required=False, allow_blank=True, max_length=2000)
