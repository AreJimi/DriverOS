"""The churn-model training pipeline, run stage by stage with live
progress so the presentation dashboard can follow it in real time.

Stages: extract -> features -> train -> evaluate -> score -> simulate.
Each stage updates the ``TrainingRun`` row (status, progress, log); the
dashboard polls ``GET /api/ml/status/`` every second while a run is
active. The run executes in a background thread; SQLite handles the
small concurrent writes from the demo load.

The pipeline never mutates driver data — it reads the imported
snapshots and writes only its own models/runs/simulations.
"""

from __future__ import annotations

import threading
import traceback

from django.db import close_old_connections
from django.utils import timezone

from fleetdata.models import DriverSnapshot
from mlengine.models import (
    ModelVersion,
    SimulationRun,
    TrainingRun,
    TrainingRunStage,
    TrainingRunStatus,
)
from mlengine.ml import features as feat
from mlengine.ml import logistic
from mlengine.services import simulation

MODEL_NAME = 'churn_logistic'

STAGES = (
    TrainingRunStage.EXTRACT,
    TrainingRunStage.FEATURES,
    TrainingRunStage.TRAIN,
    TrainingRunStage.EVALUATE,
    TrainingRunStage.SCORE,
    TrainingRunStage.SIMULATE,
)

# Rough stage weights for the progress bar (sums to 100).
STAGE_WEIGHTS = {
    TrainingRunStage.EXTRACT: 5,
    TrainingRunStage.FEATURES: 20,
    TrainingRunStage.TRAIN: 25,
    TrainingRunStage.EVALUATE: 20,
    TrainingRunStage.SCORE: 15,
    TrainingRunStage.SIMULATE: 15,
}

_lock = threading.Lock()


def _log(run: TrainingRun, message: str) -> None:
    run.log = (run.log + [f'{timezone.now().strftime("%H:%M:%S")} {message}'])[-40:]
    run.save(update_fields=['log'])


def _stage_start(run: TrainingRun, stage: str, note: str = '') -> None:
    stages = run.stages or []
    for entry in stages:
        if entry['name'] == stage:
            entry['state'] = 'running'
            entry['note'] = note
            entry['progress'] = 0
            break
    else:
        stages.append({
            'name': stage,
            'state': 'running',
            'note': note,
            'progress': 0,
        })
    run.stages = stages
    run.save(update_fields=['stages'])
    _log(run, f'{stage}: started{f" — {note}" if note else ""}')


def _stage_progress(run: TrainingRun, stage: str, fraction: float,
                    note: str | None = None) -> None:
    stages = run.stages or []
    weights_before = sum(
        STAGE_WEIGHTS.get(s['name'], 0)
        for s in stages if s['name'] != stage and s['state'] == 'done'
    )
    frac = max(0.0, min(1.0, fraction))
    for entry in stages:
        if entry['name'] == stage:
            entry['progress'] = round(frac * 100)
            if note is not None:
                entry['note'] = note
    run.stages = stages
    run.progress = min(99, round(
        (weights_before + frac * STAGE_WEIGHTS.get(stage, 0)) / 100 * 100
    ))
    run.save(update_fields=['stages', 'progress'])


def _stage_done(run: TrainingRun, stage: str, note: str = '') -> None:
    stages = run.stages or []
    for entry in stages:
        if entry['name'] == stage:
            entry['state'] = 'done'
            entry['progress'] = 100
            if note:
                entry['note'] = note
    run.stages = stages
    _log(run, f'{stage}: done{f" — {note}" if note else ""}')
    weights_done = sum(
        STAGE_WEIGHTS.get(s['name'], 0)
        for s in stages if s['state'] == 'done'
    )
    run.progress = min(99, weights_done)
    run.save(update_fields=['stages', 'progress'])


def start_training() -> TrainingRun:
    """Start a pipeline run unless one is already running."""
    with _lock:
        running = TrainingRun.objects.filter(
            status=TrainingRunStatus.RUNNING
        ).first()
        if running:
            return running
        run = TrainingRun.objects.create(
            stages=[
                {'name': stage, 'state': 'pending', 'note': '', 'progress': 0}
                for stage in STAGES
            ],
            log=[],
        )
    thread = threading.Thread(target=_execute, args=(run.pk,), daemon=True)
    thread.start()
    return run


def run_pipeline(run: TrainingRun) -> dict:
    """Execute the full pipeline synchronously on ``run``.

    Public so tests (and callers with their own worker) can run the
    stages without the background thread; ``_execute`` wraps this with
    thread-safe DB connection handling and failure capture.
    """
    result = _pipeline(run)
    run.status = TrainingRunStatus.SUCCEEDED
    run.progress = 100
    run.metrics = result['metrics']
    run.model_version = result['model_version']
    run.finished_at = timezone.now()
    run.save()
    _log(run, 'pipeline: succeeded')
    return result


def _execute(run_id: int) -> None:  # pragma: no cover - thread entry point
    run = None
    try:
        close_old_connections()
        run = TrainingRun.objects.get(pk=run_id)
        run_pipeline(run)
    except Exception as exc:  # noqa: BLE001 - surfaced to the dashboard
        if run is None:
            run = TrainingRun.objects.filter(pk=run_id).first()
        if run:
            run.status = TrainingRunStatus.FAILED
            run.error = f'{type(exc).__name__}: {exc}'
            run.finished_at = timezone.now()
            stages = run.stages or []
            for entry in stages:
                if entry['state'] == 'running':
                    entry['state'] = 'failed'
            run.stages = stages
            run.save()
            _log(run, f'pipeline: FAILED — {run.error}')
            _log(run, traceback.format_exc(limit=4))
    finally:
        close_old_connections()


def _pipeline(run: TrainingRun) -> dict:
    # ---- 1. extract ------------------------------------------------------
    _stage_start(run, TrainingRunStage.EXTRACT, 'loading driver snapshots')
    documents = list(
        DriverSnapshot.objects.order_by('driver_id').values_list('data', flat=True)
    )
    _stage_done(run, TrainingRunStage.EXTRACT, f'{len(documents)} drivers')

    # ---- 2. features -----------------------------------------------------
    _stage_start(run, TrainingRunStage.FEATURES, 'building leak-free features')
    dataset = feat.build_dataset(documents)
    names = feat.feature_names()
    positives = dataset['positives']
    total = dataset['total']
    _stage_done(
        run, TrainingRunStage.FEATURES,
        f'{total} rows · {positives} churned ({positives / max(total, 1):.0%})',
    )

    # ---- 3. train --------------------------------------------------------
    _stage_start(run, TrainingRunStage.TRAIN, 'logistic regression, L2')
    (train_x, train_y), (test_x, test_y) = logistic.time_based_split(
        dataset['matrix'],
        dataset['labels'],
        seed=logistic.DEFAULT_HYPERPARAMS['split_seed'],
        test_share=logistic.DEFAULT_HYPERPARAMS['test_share'],
    )
    _stage_progress(run, TrainingRunStage.TRAIN, 0.2,
                    f'{len(train_x)} train rows')
    model = logistic.fit(train_x, train_y)
    _stage_done(run, TrainingRunStage.TRAIN,
                f'{len(train_x)} train rows · {len(names)} features')

    # ---- 4. evaluate -----------------------------------------------------
    _stage_start(run, TrainingRunStage.EVALUATE, 'held-out test set')
    test_scores = [logistic.predict_proba(model, row) for row in test_x]
    operating_threshold = logistic.best_threshold(test_y, test_scores)
    metrics = logistic.evaluate(test_y, test_scores, threshold=operating_threshold)
    metrics['f1'] = round(2 * metrics['precision'] * metrics['recall']
                          / max(metrics['precision'] + metrics['recall'], 1e-9), 4)
    metrics['roc_curve'] = logistic.roc_curve(test_y, test_scores)
    _stage_progress(run, TrainingRunStage.EVALUATE, 0.6,
                    f"AUC {metrics['auc']:.3f}")
    _stage_done(run, TrainingRunStage.EVALUATE,
                f"AUC {metrics['auc']:.3f} · F1 {metrics['f1']:.2f} "
                f"@ p>={operating_threshold:.2f}")

    # ---- 5. score the fleet and persist the version ----------------------
    _stage_start(run, TrainingRunStage.SCORE, 'scoring the fleet')
    parent = ModelVersion.objects.filter(status='active').order_by('-version').first()
    version_number = (parent.version + 1) if parent else 1
    predictions = _score_documents(run, documents, names, model)
    mv = ModelVersion.objects.create(
        name=MODEL_NAME,
        version=version_number,
        status='active',
        feature_names=names,
        feature_weights=[
            {'name': name, 'weight': round(weight, 4)}
            for name, weight in zip(names, model['weights'])
        ],
        means=model['means'],
        stds=model['stds'],
        intercept=model['intercept'],
        hyperparams={
            **logistic.DEFAULT_HYPERPARAMS,
            'operating_threshold': operating_threshold,
        },
        metrics=metrics,
        dataset_summary={
            'rows': total,
            'churned': positives,
            'retained': total - positives,
            'excluded_blocked': len(documents) - total,
            'label': '14+ days without a completed trip',
            'leakage_exclusions': [
                'score', 'risk', 'last', 'to14', 'fun', 'cost',
                'recommended_action',
            ],
        },
        predictions=predictions,
        parent=parent,
        trained_at=timezone.now(),
    )
    if parent:
        parent.status = 'archived'
        parent.save(update_fields=['status'])
    _stage_done(run, TrainingRunStage.SCORE,
                f'v{version_number} active · {len(predictions)} scored')

    # ---- 6. baseline simulation ------------------------------------------
    _stage_start(run, TrainingRunStage.SIMULATE, 'ML-targeted campaign')
    sim = simulation.run_simulation(
        documents,
        model_version=mv,
        policy={
            'target': 'medium_and_high',
            'p_threshold': 0.35,
            'budget_cap': 0,
            'use_llm': False,
        },
        label=f'Auto after train v{version_number}',
    )
    results = sim.results
    _stage_done(
        run, TrainingRunStage.SIMULATE,
        f"{results['simulated']['targeted']} targeted · "
        f"ROI {results['comparison']['roi_vs_current']:.1f}x",
    )
    return {'metrics': metrics, 'model_version': mv}


def _score_documents(run: TrainingRun, documents: list[dict],
                     names: list[str], model: dict) -> list[dict]:
    """Churn probability, band, and top factor per driver."""
    predictions: list[dict] = []
    total = len(documents)
    for index, doc in enumerate(documents):
        built = feat.build_feature_row(doc)
        if built is None:
            continue
        segment_value, numeric_values = built
        vector = feat.row_to_vector(segment_value, numeric_values)
        p = logistic.predict_proba(model, vector)
        contributions = [
            (names[j], model['weights'][j]
             * (vector[j] - model['means'][j]) / model['stds'][j])
            for j in range(len(names))
        ]
        contributions.sort(key=lambda item: -abs(item[1]))
        band = 'High' if p >= 0.6 else 'Medium' if p >= 0.35 else 'Low'
        predictions.append({
            'driver_id': doc.get('id'),
            'p': round(p, 4),
            'band': band,
            'factors': [
                {'name': name, 'weight': round(weight, 3)}
                for name, weight in contributions[:3]
            ],
        })
        if index % 200 == 0:
            _stage_progress(run, TrainingRunStage.SCORE,
                            index / max(total, 1), f'{index}/{total} scored')
    return predictions
