"""A small, dependency-free logistic regression for the churn demo.

The backend stack (SKILL.md section 2.2, 4) has no ML library, and
adding one for a 1,000-row demo is not justified, so the model is
implemented directly: standardization, L2-regularized gradient descent,
and a deterministic seeded split. Every weight stays inspectable — the
dashboard renders the coefficients as the model's explanation.
"""

from __future__ import annotations

import math
import random

DEFAULT_HYPERPARAMS = {
    'learning_rate': 0.1,
    'epochs': 600,
    'l2': 0.01,
    'split_seed': 42,
    'test_share': 0.25,
    'class_weight': 'balanced',
}


def _class_weights(labels: list[int]) -> list[float]:
    """Balanced weights: rare positives count more per sample."""
    positives = sum(1 for y in labels if y == 1)
    negatives = len(labels) - positives
    if not positives or not negatives:
        return [1.0] * len(labels)
    total = len(labels)
    w_pos = total / (2.0 * positives)
    w_neg = total / (2.0 * negatives)
    return [w_pos if y == 1 else w_neg for y in labels]


def _sigmoid(z: float) -> float:
    if z < -35:
        return 0.0
    if z > 35:
        return 1.0
    return 1.0 / (1.0 + math.exp(-z))


def fit(
    matrix: list[list[float]],
    labels: list[int],
    hyperparams: dict | None = None,
):
    """Train on the full matrix and return weights plus preprocessing.

    Returns ``{'means', 'stds', 'weights', 'intercept'}``. Standardization
    uses the training matrix statistics; zero-variance columns are left
    unscaled (std 1).
    """
    params = dict(DEFAULT_HYPERPARAMS)
    params.update(hyperparams or {})
    n = len(matrix)
    if not n:
        raise ValueError('no training rows')
    width = len(matrix[0])

    means = [0.0] * width
    stds = [1.0] * width
    for j in range(width):
        column = [row[j] for row in matrix]
        means[j] = sum(column) / n
        variance = sum((v - means[j]) ** 2 for v in column) / n
        stds[j] = math.sqrt(variance) if variance > 1e-12 else 1.0

    scaled = [
        [(row[j] - means[j]) / stds[j] for j in range(width)]
        for row in matrix
    ]

    weights = [0.0] * width
    intercept = 0.0
    learning_rate = float(params['learning_rate'])
    l2 = float(params['l2'])
    epochs = int(params['epochs'])
    sample_weights = (
        _class_weights(labels)
        if str(params.get('class_weight')) == 'balanced'
        else [1.0] * n
    )

    for _ in range(epochs):
        grad_w = [0.0] * width
        grad_b = 0.0
        for row, label, s_weight in zip(scaled, labels, sample_weights):
            z = intercept
            for j, value in enumerate(row):
                z += weights[j] * value
            error = _sigmoid(z) - label
            for j, value in enumerate(row):
                grad_w[j] += s_weight * error * value
            grad_b += s_weight * error
        for j in range(width):
            weights[j] -= learning_rate * (grad_w[j] / n + l2 * weights[j])
        intercept -= learning_rate * (grad_b / n)

    return {'means': means, 'stds': stds, 'weights': weights,
            'intercept': intercept}


def predict_proba(model: dict, vector: list[float]) -> float:
    """Churn probability for one raw (unscaled) feature vector."""
    z = model['intercept']
    for j, value in enumerate(vector):
        z += model['weights'][j] * (value - model['means'][j]) / model['stds'][j]
    return _sigmoid(z)


def time_based_split(
    matrix: list[list[float]],
    labels: list[int],
    seed: int,
    test_share: float,
) -> tuple[tuple[list[list[float]], list[int]],
           tuple[list[list[float]], list[int]]]:
    """Deterministic shuffled split.

    The dataset has a single snapshot date (the feature report notes this
    limitation), so a true temporal split is impossible; a seeded random
    split keeps the evaluation reproducible instead of misleading.
    """
    rng = random.Random(seed)
    order = list(range(len(matrix)))
    rng.shuffle(order)
    cut = max(1, int(len(order) * (1 - test_share)))
    train_idx, test_idx = order[:cut], order[cut:]
    return (
        ([matrix[i] for i in train_idx], [labels[i] for i in train_idx]),
        ([matrix[i] for i in test_idx], [labels[i] for i in test_idx]),
    )


def roc_curve(y_true: list[int], scores: list[float], points: int = 40) -> list[dict]:
    """Downsampled ROC curve for charting."""
    pairs = sorted(zip(scores, y_true), key=lambda p: -p[0])
    positives = sum(y_true) or 1
    negatives = len(y_true) - positives or 1
    curve: list[dict] = [{'fpr': 0.0, 'tpr': 0.0}]
    tp = fp = 0
    step = max(1, len(pairs) // points)
    for i, (score, label) in enumerate(pairs):
        if label == 1:
            tp += 1
        else:
            fp += 1
        if i % step == 0 or i == len(pairs) - 1:
            curve.append({'fpr': fp / negatives, 'tpr': tp / positives})
    curve.append({'fpr': 1.0, 'tpr': 1.0})
    return curve


def auc(y_true: list[int], scores: list[float]) -> float:
    """Rank-based AUC (Mann-Whitney U), 0.5 == random."""
    positives = [s for s, y in zip(scores, y_true) if y == 1]
    negatives = [s for s, y in zip(scores, y_true) if y == 0]
    if not positives or not negatives:
        return 0.5
    wins = ties = 0.0
    for p in positives:
        for n in negatives:
            if p > n:
                wins += 1
            elif p == n:
                ties += 1
    return (wins + 0.5 * ties) / (len(positives) * len(negatives))


def best_threshold(y_true: list[int], scores: list[float]) -> float:
    """Operating point with the best F1 on the evaluation set.

    Stored with the model so the dashboard can explain where 0.5 stops
    being meaningful on an imbalanced dataset.
    """
    best_f1, best_t = 0.0, 0.5
    t = 0.05
    while t <= 0.95:
        tp = fp = fn = 0
        for score, label in zip(scores, y_true):
            predicted = 1 if score >= t else 0
            if predicted == 1 and label == 1:
                tp += 1
            elif predicted == 1 and label == 0:
                fp += 1
            elif predicted == 0 and label == 1:
                fn += 1
        if tp + fp and tp + fn:
            f1 = 2 * tp / (2 * tp + fp + fn)
            if f1 > best_f1:
                best_f1, best_t = f1, t
        t = round(t + 0.05, 2)
    return best_t


def evaluate(y_true: list[int], scores: list[float], threshold: float = 0.5) -> dict:
    """AUC plus threshold metrics and the confusion matrix."""
    tp = fp = tn = fn = 0
    for score, label in zip(scores, y_true):
        predicted = 1 if score >= threshold else 0
        if predicted == 1 and label == 1:
            tp += 1
        elif predicted == 1 and label == 0:
            fp += 1
        elif predicted == 0 and label == 0:
            tn += 1
        else:
            fn += 1
    precision = tp / (tp + fp) if tp + fp else 0.0
    recall = tp / (tp + fn) if tp + fn else 0.0
    return {
        'auc': round(auc(y_true, scores), 4),
        'threshold': threshold,
        'accuracy': round((tp + tn) / max(len(y_true), 1), 4),
        'precision': round(precision, 4),
        'recall': round(recall, 4),
        'confusion': {
            'true_positive': tp, 'false_positive': fp,
            'true_negative': tn, 'false_negative': fn,
        },
        'test_size': len(y_true),
        'positives_in_test': sum(y_true),
    }
