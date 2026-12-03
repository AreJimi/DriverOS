"""Django Admin for controlled internal operations (SKILL.md section 4)."""

from django.contrib import admin

from driveros.models import (
    AIRecommendation,
    AuditEvent,
    ChurnSignal,
    DataQualityIssue,
    DataSource,
    Driver,
    DriverActivityDaily,
    DriverLifecycleEvent,
    DriverNeed,
    DriverOffer,
    DriverPartnership,
    DriverSegmentAssignment,
    EarningsRecord,
    ImportBatch,
    Incentive,
    IncentiveEligibility,
    IncentivePayout,
    IncentiveProgress,
    OfferEvent,
    OperatingCost,
    SegmentRule,
    SupportCaseReference,
    Trip,
)


@admin.register(Driver)
class DriverAdmin(admin.ModelAdmin):
    list_display = ('driver_ref', 'city', 'account_status', 'activity_status', 'activated_at')
    list_filter = ('city', 'account_status', 'activity_status')
    search_fields = ('driver_ref',)
    readonly_fields = ('created_at', 'updated_at')


@admin.register(DriverPartnership)
class DriverPartnershipAdmin(admin.ModelAdmin):
    list_display = ('driver', 'event_type', 'effective_date')
    list_filter = ('event_type',)
    search_fields = ('driver__driver_ref',)


@admin.register(Trip)
class TripAdmin(admin.ModelAdmin):
    list_display = ('driver', 'source_trip_id', 'state', 'local_trip_date')
    list_filter = ('state',)
    search_fields = ('driver__driver_ref', 'source_trip_id')


@admin.register(DriverActivityDaily)
class DriverActivityDailyAdmin(admin.ModelAdmin):
    list_display = ('driver', 'activity_date', 'completed_trips', 'online_minutes')
    search_fields = ('driver__driver_ref',)


@admin.register(EarningsRecord)
class EarningsRecordAdmin(admin.ModelAdmin):
    list_display = ('driver', 'period_start', 'period_end', 'currency', 'is_estimated')
    search_fields = ('driver__driver_ref',)


@admin.register(OperatingCost)
class OperatingCostAdmin(admin.ModelAdmin):
    list_display = ('driver', 'cost_type', 'period_start', 'amount', 'is_estimated')
    list_filter = ('cost_type', 'is_estimated')


@admin.register(SegmentRule)
class SegmentRuleAdmin(admin.ModelAdmin):
    list_display = ('name', 'version', 'is_active', 'created_at')
    list_filter = ('name', 'is_active')


@admin.register(DriverSegmentAssignment)
class DriverSegmentAssignmentAdmin(admin.ModelAdmin):
    list_display = ('driver', 'segment', 'effective_date', 'rule')
    list_filter = ('segment',)
    search_fields = ('driver__driver_ref',)


@admin.register(ChurnSignal)
class ChurnSignalAdmin(admin.ModelAdmin):
    list_display = ('driver', 'state', 'evaluated_at', 'days_since_last_trip', 'rule_version')
    list_filter = ('state',)
    search_fields = ('driver__driver_ref',)


@admin.register(DriverLifecycleEvent)
class DriverLifecycleEventAdmin(admin.ModelAdmin):
    list_display = ('driver', 'event_type', 'occurred_at', 'trigger')
    list_filter = ('event_type',)


@admin.register(DriverNeed)
class DriverNeedAdmin(admin.ModelAdmin):
    list_display = ('driver', 'category', 'source_type', 'status', 'observed_at')
    list_filter = ('category', 'source_type', 'status')


@admin.register(SupportCaseReference)
class SupportCaseReferenceAdmin(admin.ModelAdmin):
    list_display = ('driver', 'external_case_id', 'contact_reason', 'status', 'opened_at')
    search_fields = ('driver__driver_ref', 'external_case_id')


@admin.register(AIRecommendation)
class AIRecommendationAdmin(admin.ModelAdmin):
    list_display = ('driver', 'recommendation_type', 'status', 'created_at', 'model_version')
    list_filter = ('recommendation_type', 'status')


@admin.register(Incentive)
class IncentiveAdmin(admin.ModelAdmin):
    list_display = ('code', 'title', 'status', 'starts_at', 'deadline_at', 'currency')
    list_filter = ('status',)
    search_fields = ('code', 'title')
    readonly_fields = ('created_at', 'updated_at')


@admin.register(IncentiveEligibility)
class IncentiveEligibilityAdmin(admin.ModelAdmin):
    list_display = ('driver', 'incentive', 'outcome', 'rule_version', 'evaluated_at')
    list_filter = ('outcome',)


@admin.register(DriverOffer)
class DriverOfferAdmin(admin.ModelAdmin):
    list_display = ('incentive', 'driver', 'status', 'assigned_at', 'viewed_at', 'completed_at')
    list_filter = ('status',)
    search_fields = ('driver__driver_ref', 'incentive__code')


@admin.register(OfferEvent)
class OfferEventAdmin(admin.ModelAdmin):
    list_display = ('offer', 'event_type', 'occurred_at', 'source')
    list_filter = ('event_type',)


@admin.register(IncentiveProgress)
class IncentiveProgressAdmin(admin.ModelAdmin):
    list_display = ('offer', 'current_value', 'target_value', 'last_updated_at')


@admin.register(IncentivePayout)
class IncentivePayoutAdmin(admin.ModelAdmin):
    list_display = ('offer', 'amount', 'currency', 'status', 'approved_by', 'paid_at')
    list_filter = ('status',)
    search_fields = ('idempotency_key',)


@admin.register(DataSource)
class DataSourceAdmin(admin.ModelAdmin):
    list_display = ('key', 'name', 'owner', 'is_active')


@admin.register(ImportBatch)
class ImportBatchAdmin(admin.ModelAdmin):
    list_display = (
        'source', 'dataset', 'status', 'covered_from', 'covered_to',
        'received_count', 'duplicate_count', 'rejected_count',
    )
    list_filter = ('status', 'source')


@admin.register(DataQualityIssue)
class DataQualityIssueAdmin(admin.ModelAdmin):
    list_display = ('batch', 'severity', 'field_name', 'affected_count', 'created_at')
    list_filter = ('severity',)


@admin.register(AuditEvent)
class AuditEventAdmin(admin.ModelAdmin):
    list_display = ('actor', 'action', 'object_type', 'object_id', 'created_at')
    search_fields = ('action', 'object_type')
