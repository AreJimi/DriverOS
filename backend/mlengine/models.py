"""Models for the ML process: churn model versions, training runs,
campaign simulations, and LLM offer-driver decisions.

The engine is versioned so every model, simulation, and agent decision
is auditable and reversible (SKILL.md sections 6.2, 6.3, 10).
"""

from django.db import models


class ModelVersionStatus(models.TextChoices):
    TRAINING = 'training'
    ACTIVE = 'active'
    ARCHIVED = 'archived'
    ROLLED_BACK = 'rolled_back'


class ModelVersion(models.Model):
    """One trained churn model. Exactly one is ``active`` at a time.

    ``parent`` links the version the active weights were rolled back
    from (or the version a retrain started from), so the whole lineage
    can be replayed in the demo.
    """

    name = models.CharField(max_length=120)
    version = models.PositiveIntegerField(default=1)
    algorithm = models.CharField(max_length=80, default='logistic-regression')
    status = models.CharField(
        max_length=20, choices=ModelVersionStatus.choices,
        default=ModelVersionStatus.TRAINING, db_index=True,
    )
    feature_names = models.JSONField(default=list)
    feature_weights = models.JSONField(default=list)
    means = models.JSONField(default=list)
    stds = models.JSONField(default=list)
    intercept = models.FloatField(default=0.0)
    hyperparams = models.JSONField(default=dict)
    metrics = models.JSONField(default=dict)
    dataset_summary = models.JSONField(default=dict)
    predictions = models.JSONField(
        default=list,
        help_text='Per-driver churn probability, band, and top factors.',
    )
    parent = models.ForeignKey(
        'self', null=True, blank=True, on_delete=models.SET_NULL,
        related_name='children',
    )
    trained_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-version']
        verbose_name = 'model version'
        verbose_name_plural = 'model versions'

    def __str__(self) -> str:
        return f'{self.name} v{self.version} ({self.status})'



class TrainingRunStage(models.TextChoices):
    EXTRACT = 'extract'
    FEATURES = 'features'
    TRAIN = 'train'
    EVALUATE = 'evaluate'
    SCORE = 'score'
    SIMULATE = 'simulate'


class TrainingRunStatus(models.TextChoices):
    RUNNING = 'running'
    SUCCEEDED = 'succeeded'
    FAILED = 'failed'


class TrainingRun(models.Model):
    """One execution of the ML pipeline, tracked stage by stage.

    The dashboard polls ``GET /api/ml/status/`` while a run is active to
    show live progress during the presentation demo.
    """

    status = models.CharField(
        max_length=12, choices=TrainingRunStatus.choices,
        default=TrainingRunStatus.RUNNING, db_index=True,
    )
    progress = models.PositiveSmallIntegerField(default=0)
    stages = models.JSONField(default=list)
    log = models.JSONField(default=list)
    metrics = models.JSONField(default=dict)
    error = models.TextField(blank=True, default='')
    model_version = models.ForeignKey(
        ModelVersion, null=True, blank=True, on_delete=models.SET_NULL,
        related_name='runs',
    )
    started_at = models.DateTimeField(auto_now_add=True)
    finished_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-started_at']
        verbose_name = 'training run'
        verbose_name_plural = 'training runs'


class SimulationStatus(models.TextChoices):
    DRAFT = 'draft'
    APPLIED = 'applied'
    ROLLED_BACK = 'rolled_back'


class SimulationRun(models.Model):
    """One simulated retention campaign, kept so it can be rolled back.

    ``policy`` stores exactly what was asked (target band, probability
    threshold, budget cap, LLM driver); ``results`` stores the per-driver
    assignment so the dashboard can replay or undo it.
    """

    label = models.CharField(max_length=160, blank=True, default='')
    policy = models.JSONField(default=dict)
    model_version = models.ForeignKey(
        ModelVersion, null=True, blank=True, on_delete=models.SET_NULL,
        related_name='simulations',
    )
    status = models.CharField(
        max_length=16, choices=SimulationStatus.choices,
        default=SimulationStatus.DRAFT, db_index=True,
    )
    results = models.JSONField(default=dict)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']
        verbose_name = 'simulation run'
        verbose_name_plural = 'simulation runs'


class AgentDecision(models.Model):
    """One LLM offer selection, with its reasoning and guard verdict.

    Append-only audit trail: decisions are never edited or deleted; a
    rollback is recorded as a new event.
    """

    driver_id = models.BigIntegerField(db_index=True)
    llm_id = models.CharField(max_length=60)
    llm_label = models.CharField(max_length=120, blank=True, default='')
    offer_id = models.CharField(max_length=60)
    offer_name = models.CharField(max_length=160, blank=True, default='')
    reasoning = models.TextField(blank=True, default='')
    confidence = models.FloatField(null=True, blank=True)
    churn_probability = models.FloatField(null=True, blank=True)
    cost = models.BigIntegerField(default=0)
    value = models.BigIntegerField(default=0)
    guard_ok = models.BooleanField(default=False)
    guard_notes = models.TextField(blank=True, default='')
    simulated = models.BooleanField(
        default=False,
        help_text='True when a provider was unreachable and the local '
                  'reasoning engine answered instead.',
    )
    model = models.CharField(max_length=120, blank=True, default='')
    prompt_tokens = models.BigIntegerField(null=True, blank=True)
    completion_tokens = models.BigIntegerField(null=True, blank=True)
    total_tokens = models.BigIntegerField(null=True, blank=True)
    latency_ms = models.BigIntegerField(null=True, blank=True)
    raw_response = models.JSONField(default=dict)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']
        verbose_name = 'agent decision'
        verbose_name_plural = 'agent decisions'

    def __str__(self) -> str:
        return f'AgentDecision(driver={self.driver_id}, llm={self.llm_id})'


    def __str__(self) -> str:
        return f'SimulationRun({self.pk}, {self.status})'


    def __str__(self) -> str:
        return f'TrainingRun({self.pk}, {self.status}, {self.progress}%)'
