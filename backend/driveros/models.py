"""
DriverOS core domain models: drivers, partnerships, trips, activity,
earnings, and operating costs.

Design notes (SKILL.md sections 3.1-3.5, 5.1, 9):
- Money uses DecimalField; timestamps are timezone-aware.
- Account status is distinct from activity status.
- Actual, estimated, and unavailable values are kept distinct.
- A missing value is never treated as zero: nullable fields + explicit
  ``is_estimated`` flags carry provenance.
"""

from django.conf import settings
from django.db import models


class AccountStatus(models.TextChoices):
    PENDING = 'pending', 'Pending activation'
    ACTIVE = 'active', 'Active'
    SUSPENDED = 'suspended', 'Suspended'
    DEACTIVATED = 'deactivated', 'Deactivated'


class ActivityStatus(models.TextChoices):
    ACTIVE = 'active', 'Active'
    DECLINING = 'declining', 'Declining'
    INACTIVE = 'inactive', 'Inactive'
    CHURNED = 'churned', 'Churned'
    REACTIVATED = 'reactivated', 'Reactivated'


class Driver(models.Model):
    """Canonical driver profile (SKILL.md section 3.1)."""

    # Auth user for driver-facing API identity (one-to-one).
    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='driver_profile',
    )
    # Stable internal identifier.
    driver_ref = models.CharField(max_length=64, unique=True)
    # Source-system identifiers, e.g. {"snapp": "12345"}.
    source_ids = models.JSONField(default=dict, blank=True)

    city = models.CharField(max_length=64, db_index=True)
    service_region = models.CharField(max_length=64, blank=True)

    activated_at = models.DateTimeField(null=True, blank=True)
    account_status = models.CharField(
        max_length=20,
        choices=AccountStatus.choices,
        default=AccountStatus.PENDING,
        db_index=True,
    )
    # Kept separate from account_status on purpose.
    activity_status = models.CharField(
        max_length=20,
        choices=ActivityStatus.choices,
        default=ActivityStatus.INACTIVE,
        db_index=True,
    )

    preferred_locale = models.CharField(max_length=10, blank=True)
    time_zone = models.CharField(max_length=64, default='Asia/Tehran')
    notification_preferences = models.JSONField(default=dict, blank=True)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        indexes = [models.Index(fields=['city', 'account_status'])]

    def __str__(self) -> str:
        return f'Driver {self.driver_ref} ({self.city})'


class PartnershipEventType(models.TextChoices):
    STARTED = 'started', 'Partnership started'
    PAUSED = 'paused', 'Partnership paused'
    RESUMED = 'resumed', 'Partnership resumed'
    ENDED = 'ended', 'Partnership ended'
    MILESTONE = 'milestone', 'Milestone reached'


class DriverPartnership(models.Model):
    """Partnership history event (SKILL.md section 3.1)."""

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='partnership_events'
    )
    event_type = models.CharField(max_length=20, choices=PartnershipEventType.choices)
    effective_date = models.DateField(db_index=True)
    notes = models.TextField(blank=True)

    source = models.ForeignKey(
        'driveros.DataSource',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='partnership_events',
    )

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['effective_date', 'id']
        indexes = [models.Index(fields=['driver', 'effective_date'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} {self.event_type} @ {self.effective_date}'


class TripState(models.TextChoices):
    COMPLETED = 'completed', 'Completed'
    CANCELLED = 'cancelled', 'Cancelled'
    REVERSED = 'reversed', 'Reversed'


class Trip(models.Model):
    """A trip as supplied by source systems (SKILL.md section 3.2)."""

    driver = models.ForeignKey(Driver, on_delete=models.CASCADE, related_name='trips')
    source_trip_id = models.CharField(max_length=64)
    state = models.CharField(max_length=20, choices=TripState.choices, db_index=True)

    # Local calendar day of trip completion in the driver's time zone.
    local_trip_date = models.DateField(db_index=True)
    completed_at = models.DateTimeField(null=True, blank=True)

    distance_km = models.DecimalField(
        max_digits=10, decimal_places=3, null=True, blank=True
    )
    duration_minutes = models.PositiveIntegerField(null=True, blank=True)

    source = models.ForeignKey(
        'driveros.DataSource',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='trips',
    )
    import_batch = models.ForeignKey(
        'driveros.ImportBatch',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='trips',
    )

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['driver', 'source_trip_id'],
                name='uniq_trip_per_driver_source_id',
            )
        ]
        indexes = [models.Index(fields=['driver', 'local_trip_date', 'state'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} trip {self.source_trip_id} ({self.state})'


class DriverActivityDaily(models.Model):
    """Per-local-day activity aggregates (SKILL.md sections 3.2, 9).

    ``active_days`` are derived from rows where completed_trips >= 1.
    Nulls mean "not reported by the source", never zero.
    """

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='activity_daily'
    )
    activity_date = models.DateField(db_index=True)

    completed_trips = models.PositiveIntegerField(default=0)
    online_minutes = models.PositiveIntegerField(null=True, blank=True)
    distance_km = models.DecimalField(
        max_digits=10, decimal_places=3, null=True, blank=True
    )

    source = models.ForeignKey(
        'driveros.DataSource',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='activity_daily',
    )
    import_batch = models.ForeignKey(
        'driveros.ImportBatch',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='activity_daily',
    )

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['driver', 'activity_date'],
                name='uniq_activity_daily_per_driver_date',
            )
        ]
        ordering = ['activity_date']

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} @ {self.activity_date}: {self.completed_trips} trips'


class EarningsRecord(models.Model):
    """Period-scoped earnings totals (SKILL.md sections 3.5, 9).

    Monetary components are nullable: null = not reported by the source.
    ``is_estimated`` distinguishes estimated from actual values.
    """

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='earnings_records'
    )
    period_start = models.DateField()
    period_end = models.DateField()
    currency = models.CharField(max_length=3, default='IRR')

    gross_fares = models.DecimalField(
        max_digits=18, decimal_places=2, null=True, blank=True
    )
    commissions = models.DecimalField(
        max_digits=18, decimal_places=2, null=True, blank=True
    )
    other_deductions = models.DecimalField(
        max_digits=18, decimal_places=2, null=True, blank=True
    )
    bonuses = models.DecimalField(
        max_digits=18, decimal_places=2, null=True, blank=True
    )

    is_estimated = models.BooleanField(default=False)

    source = models.ForeignKey(
        'driveros.DataSource',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='earnings_records',
    )
    import_batch = models.ForeignKey(
        'driveros.ImportBatch',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='earnings_records',
    )

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['driver', 'period_start', 'period_end', 'currency'],
                name='uniq_earnings_per_driver_period_currency',
            ),
            models.CheckConstraint(
                check=models.Q(period_end__gte=models.F('period_start')),
                name='earnings_period_end_gte_start',
            ),
        ]
        ordering = ['period_start']

    def __str__(self) -> str:
        return (
            f'{self.driver.driver_ref} earnings {self.period_start}..{self.period_end}'
        )


class OperatingCostType(models.TextChoices):
    FUEL = 'fuel', 'Fuel'
    MAINTENANCE = 'maintenance', 'Maintenance'
    OTHER = 'other', 'Other'


class OperatingCost(models.Model):
    """Fuel/maintenance and other operating costs (SKILL.md section 3.5).

    ``estimation_method`` documents how an estimated value was produced;
    estimated costs must never be presented as verified actuals.
    """

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='operating_costs'
    )
    cost_type = models.CharField(max_length=20, choices=OperatingCostType.choices)
    period_start = models.DateField()
    period_end = models.DateField()
    currency = models.CharField(max_length=3, default='IRR')

    amount = models.DecimalField(max_digits=18, decimal_places=2)
    is_estimated = models.BooleanField(default=False)
    estimation_method = models.CharField(max_length=128, blank=True)

    source = models.ForeignKey(
        'driveros.DataSource',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='operating_costs',
    )
    import_batch = models.ForeignKey(
        'driveros.ImportBatch',
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name='operating_costs',
    )

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.CheckConstraint(
                check=models.Q(period_end__gte=models.F('period_start')),
                name='operating_cost_period_end_gte_start',
            ),
        ]
        indexes = [models.Index(fields=['driver', 'cost_type', 'period_start'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} {self.cost_type} cost {self.period_start}..{self.period_end}'


# ---------------------------------------------------------------------------
# Driver intelligence: segments, lifecycle/churn, needs, recommendations
# ---------------------------------------------------------------------------


class SegmentName(models.TextChoices):
    FULL_TIME = 'full_time', 'Full-time'
    PART_TIME = 'part_time', 'Part-time'
    NEWLY_ACTIVE = 'newly_active', 'Newly active'
    IRREGULAR = 'irregular', 'Irregular'


class SegmentRule(models.Model):
    """Versioned, configurable segment rules (SKILL.md section 3.3).

    ``parameters`` holds the rule thresholds, e.g.
    ``{"min_active_days": 15, "window_days": 30}``. Rules are never
    hard-coded into product logic; assignments always record the
    rule/version used.
    """

    name = models.CharField(max_length=32, choices=SegmentName.choices)
    version = models.PositiveIntegerField(default=1)
    parameters = models.JSONField(default=dict)
    is_active = models.BooleanField(default=True)

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['name', 'version'], name='uniq_segment_rule_name_version'
            )
        ]

    def __str__(self) -> str:
        return f'{self.name} rule v{self.version}'


class DriverSegmentAssignment(models.Model):
    """A segment assignment with evidence (SKILL.md section 3.3)."""

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='segment_assignments'
    )
    segment = models.CharField(max_length=32, choices=SegmentName.choices)
    rule = models.ForeignKey(SegmentRule, on_delete=models.PROTECT, related_name='assignments')

    effective_date = models.DateField()
    evaluated_at = models.DateTimeField()

    # Metrics that produced the assignment, e.g. {"active_days_30d": 18}.
    evidence = models.JSONField(default=dict)
    confidence = models.DecimalField(
        max_digits=4, decimal_places=3, null=True, blank=True
    )

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['driver', 'effective_date'],
                name='uniq_segment_assignment_per_driver_day',
            )
        ]
        ordering = ['-effective_date']
        indexes = [models.Index(fields=['driver', '-effective_date'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} -> {self.segment} @ {self.effective_date}'


class ChurnSignalState(models.TextChoices):
    HEALTHY = 'healthy', 'Healthy'
    DECLINING = 'declining', 'Declining activity'
    APPROACHING = 'approaching', 'Approaching inactivity threshold'
    CHURNED = 'churned', 'Churned'
    REACTIVATED = 'reactivated', 'Reactivated'


class ChurnSignal(models.Model):
    """Churn lifecycle signal with evidence (SKILL.md section 3.4).

    The default threshold is 14 days without a completed trip and is
    configurable via ``DRIVEROS['CHURN_THRESHOLD_DAYS']``. Evidence and
    rule version are stored so outcomes remain explainable.
    """

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='churn_signals'
    )
    state = models.CharField(max_length=20, choices=ChurnSignalState.choices, db_index=True)
    evaluated_at = models.DateTimeField()

    days_since_last_trip = models.PositiveIntegerField(null=True, blank=True)
    threshold_days = models.PositiveIntegerField()
    warning_days = models.PositiveIntegerField()

    evidence = models.JSONField(default=dict)
    rule_version = models.CharField(max_length=32)

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-evaluated_at']
        indexes = [models.Index(fields=['driver', '-evaluated_at'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} churn signal {self.state} @ {self.evaluated_at:%Y-%m-%d}'


class LifecycleEventType(models.TextChoices):
    ACTIVATED = 'activated', 'Activated'
    DECLINE_DETECTED = 'decline_detected', 'Decline detected'
    CHURNED = 'churned', 'Churned'
    REACTIVATED = 'reactivated', 'Reactivated'
    MILESTONE = 'milestone', 'Milestone'


class DriverLifecycleEvent(models.Model):
    """Append-only lifecycle event (SKILL.md sections 3.4, 5.1).

    ``trigger`` records the known trigger or intervention; unverified
    hypotheses must be stored in ``hypothesis`` instead.
    """

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='lifecycle_events'
    )
    event_type = models.CharField(max_length=32, choices=LifecycleEventType.choices)
    occurred_at = models.DateTimeField(db_index=True)

    # Link a reactivation to its preceding churn episode when known.
    related_signal = models.ForeignKey(
        ChurnSignal, null=True, blank=True, on_delete=models.SET_NULL, related_name='lifecycle_events'
    )
    trigger = models.CharField(max_length=255, blank=True)
    hypothesis = models.TextField(blank=True)

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-occurred_at']

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} {self.event_type} @ {self.occurred_at:%Y-%m-%d}'


class NeedSource(models.TextChoices):
    DRIVER_REPORTED = 'driver_reported', 'Driver-reported'
    SYSTEM_OBSERVED = 'system_observed', 'System-observed'
    HYPOTHESIS = 'hypothesis', 'Analytical hypothesis'


class NeedStatus(models.TextChoices):
    OPEN = 'open', 'Open'
    ACKNOWLEDGED = 'acknowledged', 'Acknowledged'
    ADDRESSED = 'addressed', 'Addressed'
    DISMISSED = 'dismissed', 'Dismissed'


class DriverNeed(models.Model):
    """Driver needs and pain points (SKILL.md section 3.8)."""

    driver = models.ForeignKey(Driver, on_delete=models.CASCADE, related_name='needs')
    category = models.CharField(max_length=64)
    description = models.TextField(blank=True)

    source_type = models.CharField(max_length=20, choices=NeedSource.choices)
    observed_at = models.DateTimeField()
    status = models.CharField(max_length=20, choices=NeedStatus.choices, default=NeedStatus.OPEN)
    confidence = models.DecimalField(max_digits=4, decimal_places=3, null=True, blank=True)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-observed_at']
        indexes = [models.Index(fields=['driver', 'status'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} need: {self.category}'


class SupportCaseReference(models.Model):
    """Reference-level support case data (SKILL.md section 3.8).

    Internal support notes and sensitive case details must stay in the
    support system of record; only permitted summary fields are stored.
    """

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='support_cases'
    )
    external_case_id = models.CharField(max_length=64)
    contact_reason = models.CharField(max_length=128)
    status = models.CharField(max_length=32)
    is_repeat_contact = models.BooleanField(default=False)
    opened_at = models.DateTimeField()
    resolved_at = models.DateTimeField(null=True, blank=True)
    outcome = models.CharField(max_length=128, blank=True)

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['driver', 'external_case_id'],
                name='uniq_support_case_per_driver_external_id',
            )
        ]
        ordering = ['-opened_at']

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} case {self.external_case_id} ({self.status})'


class RecommendationType(models.TextChoices):
    DAILY_ACTION = 'daily_action', 'Personalized daily action'
    GROWTH_PLAN = 'growth_plan', 'Long-term growth plan'
    CHURN_RISK = 'churn_risk', 'Churn-risk signal'
    NEEDS_SUMMARY = 'needs_summary', 'Driver-needs summary'
    INCENTIVE_SUGGESTION = 'incentive_suggestion', 'Incentive suggestion'
    PARTNER_MATCH = 'partner_match', 'Partner match'
    SUPPORT_INTERVENTION = 'support_intervention', 'Support intervention'


class RecommendationStatus(models.TextChoices):
    PROPOSED = 'proposed', 'Proposed'
    APPROVED = 'approved', 'Approved'
    DELIVERED = 'delivered', 'Delivered'
    DISMISSED = 'dismissed', 'Dismissed'
    COMPLETED = 'completed', 'Completed'
    EXPIRED = 'expired', 'Expired'


class AIRecommendation(models.Model):
    """Explainable recommendation (SKILL.md section 6.2).

    Facts, driver-reported information, and model hypotheses are kept
    separate; a prediction is never presented as a confirmed cause.
    """

    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='recommendations'
    )
    recommendation_type = models.CharField(
        max_length=32, choices=RecommendationType.choices
    )
    action = models.CharField(max_length=255)

    evidence = models.JSONField(default=dict)
    evidence_window_days = models.PositiveIntegerField(null=True, blank=True)
    data_freshness = models.JSONField(default=dict)
    confidence = models.DecimalField(max_digits=4, decimal_places=3, null=True, blank=True)
    model_version = models.CharField(max_length=32)

    expected_benefit = models.CharField(max_length=255, blank=True)
    potential_cost = models.CharField(max_length=255, blank=True)

    status = models.CharField(
        max_length=20, choices=RecommendationStatus.choices, default=RecommendationStatus.PROPOSED
    )
    created_at = models.DateTimeField(auto_now_add=True)
    expires_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at']
        indexes = [models.Index(fields=['driver', 'status'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} {self.recommendation_type}: {self.action}'


class RecommendationFeedback(models.Model):
    """Driver/staff feedback on a recommendation (SKILL.md section 6.3)."""

    recommendation = models.ForeignKey(
        AIRecommendation, on_delete=models.CASCADE, related_name='feedback'
    )
    is_useful = models.BooleanField()
    comment = models.TextField(blank=True)
    submitted_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL
    )
    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self) -> str:
        return f'Feedback on #{self.recommendation_id}: {"useful" if self.is_useful else "not useful"}'


# ---------------------------------------------------------------------------
# Incentives: catalog, eligibility, exposure, progress, payouts
# ---------------------------------------------------------------------------


class IncentiveStatus(models.TextChoices):
    DRAFT = 'draft', 'Draft'
    PENDING_APPROVAL = 'pending_approval', 'Pending approval'
    APPROVED = 'approved', 'Approved'
    LIVE = 'live', 'Live'
    PAUSED = 'paused', 'Paused'
    EXPIRED = 'expired', 'Expired'
    CANCELLED = 'cancelled', 'Cancelled'


class Incentive(models.Model):
    """Incentive catalog entry (SKILL.md section 3.6).

    Driver reward value and cost to Snapp are separate fields; cost
    state distinguishes forecast, accrued, and paid amounts.
    """

    code = models.SlugField(max_length=64, unique=True)
    title = models.CharField(max_length=255)
    description = models.TextField(blank=True)

    # Qualification criteria and exclusions, evaluated server-side.
    qualifying_criteria = models.JSONField(default=dict)
    exclusions = models.JSONField(default=dict, blank=True)

    target_metric = models.CharField(max_length=64)
    target_value = models.DecimalField(max_digits=12, decimal_places=2)
    measurement_window_days = models.PositiveIntegerField()

    starts_at = models.DateTimeField()
    deadline_at = models.DateTimeField()
    expires_at = models.DateTimeField()

    payout_rule = models.JSONField(default=dict)
    payout_cap = models.DecimalField(max_digits=18, decimal_places=2, null=True, blank=True)
    currency = models.CharField(max_length=3, default='IRR')
    eligibility_rule_version = models.CharField(max_length=32)

    # Applicability.
    markets = models.JSONField(default=list)  # e.g. ["Tehran"]
    segments = models.JSONField(default=list)  # e.g. ["part_time"]; empty = all
    campaign = models.CharField(max_length=64, blank=True)

    # Economics: reward to driver vs cost to Snapp.
    cost_to_snapp_forecast = models.DecimalField(
        max_digits=18, decimal_places=2, null=True, blank=True
    )
    cost_to_snapp_accrued = models.DecimalField(
        max_digits=18, decimal_places=2, null=True, blank=True
    )
    cost_to_snapp_paid = models.DecimalField(
        max_digits=18, decimal_places=2, null=True, blank=True
    )
    funding_source = models.CharField(max_length=128, blank=True)

    status = models.CharField(max_length=20, choices=IncentiveStatus.choices, default=IncentiveStatus.DRAFT)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-starts_at']

    def __str__(self) -> str:
        return f'Incentive {self.code} ({self.status})'


class EligibilityOutcome(models.TextChoices):
    ELIGIBLE = 'eligible', 'Eligible'
    INELIGIBLE = 'ineligible', 'Ineligible'


class IncentiveEligibility(models.Model):
    """Reproducible eligibility evaluation record (SKILL.md section 3.6).

    Re-running the same rule version against the same input snapshot
    must produce the same outcome.
    """

    incentive = models.ForeignKey(
        Incentive, on_delete=models.CASCADE, related_name='eligibility_records'
    )
    driver = models.ForeignKey(
        Driver, on_delete=models.CASCADE, related_name='eligibility_records'
    )
    outcome = models.CharField(max_length=12, choices=EligibilityOutcome.choices)
    rule_version = models.CharField(max_length=32)
    evaluated_at = models.DateTimeField()
    input_snapshot = models.JSONField(default=dict)
    reasons = models.JSONField(default=list)

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['incentive', 'driver', 'rule_version', 'evaluated_at'],
                name='uniq_eligibility_evaluation',
            )
        ]
        indexes = [models.Index(fields=['driver', 'outcome'])]

    def __str__(self) -> str:
        return f'{self.driver.driver_ref} x {self.incentive.code}: {self.outcome}'


class OfferStatus(models.TextChoices):
    CREATED = 'created', 'Created'
    SENT = 'sent', 'Sent'
    VIEWED = 'viewed', 'Viewed'
    ACCEPTED = 'accepted', 'Accepted'
    COMPLETED = 'completed', 'Target completed'
    MISSED = 'missed', 'Target missed'
    APPROVED_FOR_PAYOUT = 'approved_for_payout', 'Approved for payout'
    PAID = 'paid', 'Paid'
    PAYOUT_FAILED = 'payout_failed', 'Payout failed'
    CANCELLED = 'cancelled', 'Cancelled'
    EXPIRED = 'expired', 'Expired'


class DriverOffer(models.Model):
    """Offer lifecycle record (SKILL.md sections 3.7, 5.1).

    Exposure events are append-only; "viewed" is never inferred from
    delivery.
    """

    incentive = models.ForeignKey(
        Incentive, on_delete=models.PROTECT, related_name='offers'
    )
    driver = models.ForeignKey(Driver, on_delete=models.CASCADE, related_name='offers')
    status = models.CharField(max_length=24, choices=OfferStatus.choices, default=OfferStatus.CREATED)

    assigned_at = models.DateTimeField(auto_now_add=True)
    sent_at = models.DateTimeField(null=True, blank=True)
    viewed_at = models.DateTimeField(null=True, blank=True)
    accepted_at = models.DateTimeField(null=True, blank=True)
    completed_at = models.DateTimeField(null=True, blank=True)
    closed_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=['incentive', 'driver'], name='uniq_offer_per_driver_incentive'
            )
        ]
        indexes = [models.Index(fields=['driver', 'status'])]

    def __str__(self) -> str:
        return f'Offer {self.incentive.code} -> {self.driver.driver_ref} ({self.status})'


class OfferEventType(models.TextChoices):
    CREATED = 'created', 'Created'
    SENT = 'sent', 'Sent'
    VIEWED = 'viewed', 'Viewed'
    ACCEPTED = 'accepted', 'Accepted'
    PROGRESS_UPDATED = 'progress_updated', 'Progress updated'
    TARGET_COMPLETED = 'target_completed', 'Target completed'
    TARGET_MISSED = 'target_missed', 'Target missed'
    APPROVED_FOR_PAYOUT = 'approved_for_payout', 'Approved for payout'
    PAID = 'paid', 'Paid'
    PAYOUT_FAILED = 'payout_failed', 'Payout failed'
    CANCELLED = 'cancelled', 'Cancelled'
    EXPIRED = 'expired', 'Expired'


class OfferEvent(models.Model):
    """Append-only offer exposure event with dedup key (SKILL.md 3.7)."""

    offer = models.ForeignKey(DriverOffer, on_delete=models.CASCADE, related_name='events')
    event_type = models.CharField(max_length=24, choices=OfferEventType.choices)
    occurred_at = models.DateTimeField()
    source = models.CharField(max_length=64, blank=True)
    # Client-supplied idempotency key; duplicates are rejected.
    dedup_key = models.CharField(max_length=128, unique=True)
    payload = models.JSONField(default=dict, blank=True)

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['occurred_at']

    def __str__(self) -> str:
        return f'{self.offer_id} {self.event_type} @ {self.occurred_at:%Y-%m-%dT%H:%M}'


class IncentiveProgress(models.Model):
    """Server-side progress toward an offer target (SKILL.md 3.7).

    Client-reported progress is never authoritative; it is stored as
    reported and reconciled against backend-computed values.
    """

    offer = models.OneToOneField(
        DriverOffer, on_delete=models.CASCADE, related_name='progress'
    )
    current_value = models.DecimalField(max_digits=12, decimal_places=2, default=0)
    target_value = models.DecimalField(max_digits=12, decimal_places=2)
    last_updated_at = models.DateTimeField(auto_now=True)
    last_reported_by_client_at = models.DateTimeField(null=True, blank=True)

    def __str__(self) -> str:
        return f'Progress {self.offer_id}: {self.current_value}/{self.target_value}'


class PayoutStatus(models.TextChoices):
    PENDING = 'pending', 'Pending approval'
    APPROVED = 'approved', 'Approved'
    PAID = 'paid', 'Paid'
    FAILED = 'failed', 'Failed'
    CANCELLED = 'cancelled', 'Cancelled'


class IncentivePayout(models.Model):
    """Payout with idempotency protection (SKILL.md sections 3.6, 3.7)."""

    offer = models.ForeignKey(DriverOffer, on_delete=models.PROTECT, related_name='payouts')
    amount = models.DecimalField(max_digits=18, decimal_places=2)
    currency = models.CharField(max_length=3, default='IRR')
    status = models.CharField(max_length=12, choices=PayoutStatus.choices, default=PayoutStatus.PENDING)
    # External payment-provider idempotency key.
    idempotency_key = models.CharField(max_length=128, unique=True)
    approved_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL,
        related_name='approved_payouts',
    )
    paid_at = models.DateTimeField(null=True, blank=True)
    failure_reason = models.CharField(max_length=255, blank=True)

    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self) -> str:
        return f'Payout {self.idempotency_key}: {self.amount} {self.currency} ({self.status})'


# ---------------------------------------------------------------------------
# Data coverage and quality (SKILL.md section 3.9)
# ---------------------------------------------------------------------------


class DataSource(models.Model):
    """Registered external source system (SKILL.md sections 3.9, 4)."""

    key = models.SlugField(max_length=64, unique=True)
    name = models.CharField(max_length=128)
    owner = models.CharField(max_length=128, blank=True)
    is_active = models.BooleanField(default=True)

    created_at = models.DateTimeField(auto_now_add=True)

    def __str__(self) -> str:
        return f'DataSource {self.key}'


class ImportBatchStatus(models.TextChoices):
    RUNNING = 'running', 'Running'
    SUCCEEDED = 'succeeded', 'Succeeded'
    PARTIAL = 'partial', 'Partial failure'
    FAILED = 'failed', 'Failed'


class ImportBatch(models.Model):
    """Import/sync batch with coverage and validation summary (SKILL.md 3.9)."""

    source = models.ForeignKey(DataSource, on_delete=models.CASCADE, related_name='import_batches')
    dataset = models.CharField(max_length=64)  # e.g. "trips", "earnings"
    status = models.CharField(max_length=12, choices=ImportBatchStatus.choices, default=ImportBatchStatus.RUNNING)

    covered_from = models.DateField(null=True, blank=True)
    covered_to = models.DateField(null=True, blank=True)
    ingested_at = models.DateTimeField(auto_now_add=True)

    expected_count = models.PositiveIntegerField(null=True, blank=True)
    received_count = models.PositiveIntegerField(null=True, blank=True)
    duplicate_count = models.PositiveIntegerField(default=0)
    rejected_count = models.PositiveIntegerField(default=0)
    stale_count = models.PositiveIntegerField(default=0)
    corrected_count = models.PositiveIntegerField(default=0)
    missing_field_summary = models.JSONField(default=dict, blank=True)
    failure_reason = models.TextField(blank=True)

    class Meta:
        ordering = ['-ingested_at']
        indexes = [models.Index(fields=['source', 'dataset', '-ingested_at'])]

    def __str__(self) -> str:
        return f'{self.source.key}/{self.dataset} batch #{self.pk} ({self.status})'


class DataQualityIssueSeverity(models.TextChoices):
    INFO = 'info', 'Info'
    WARNING = 'warning', 'Warning'
    CRITICAL = 'critical', 'Critical'


class DataQualityIssue(models.Model):
    """Data quality issue tied to a batch (SKILL.md section 3.9)."""

    batch = models.ForeignKey(ImportBatch, on_delete=models.CASCADE, related_name='quality_issues')
    severity = models.CharField(
        max_length=10, choices=DataQualityIssueSeverity.choices, default=DataQualityIssueSeverity.WARNING
    )
    field_name = models.CharField(max_length=64, blank=True)
    description = models.TextField()
    affected_count = models.PositiveIntegerField(default=0)
    city = models.CharField(max_length=64, blank=True)
    driver_segment = models.CharField(max_length=32, blank=True)

    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self) -> str:
        return f'Quality issue #{self.pk} ({self.severity}): {self.description[:50]}'


class AuditEvent(models.Model):
    """Audit trail for sensitive reads and material changes (SKILL.md 5.3)."""

    actor = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True, on_delete=models.SET_NULL,
        related_name='audit_events',
    )
    action = models.CharField(max_length=64)
    object_type = models.CharField(max_length=64)
    object_id = models.CharField(max_length=64, blank=True)
    detail = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self) -> str:
        return f'Audit {self.action} on {self.object_type}#{self.object_id}'


class SuperappHandoffToken(models.Model):
    """Single-use, short-lived token for superapp → DriverOS handoff.

    A superapp (e.g. the Snapp main app) requests a handoff token from
    the backend for a specific driver after its own authenticated
    session. The DriverOS app exchanges the handoff token for a normal
    driver API token. Tokens are single-use and expire quickly so a
    leaked value has minimal value.
    """

    key = models.CharField(max_length=64, unique=True, editable=False)
    driver = models.ForeignKey(
        'Driver', on_delete=models.CASCADE, related_name='handoff_tokens'
    )
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, blank=True,
        on_delete=models.SET_NULL, related_name='created_handoff_tokens',
    )
    created_at = models.DateTimeField(auto_now_add=True)
    expires_at = models.DateTimeField()
    used_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self) -> str:
        return f'Handoff for {self.driver.driver_ref} (used={self.used_at is not None})'

    @property
    def is_expired(self) -> bool:
        from django.utils import timezone

        return timezone.now() >= self.expires_at

    @property
    def is_usable(self) -> bool:
        return self.used_at is None and not self.is_expired
