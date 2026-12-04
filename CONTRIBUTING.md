# Contributing to DriverOS

Welcome! This document explains how the project is wired together and —
in depth — how the **machine-learning (ML)** and **large-language-model
(LLM)** processes work, so you can change them confidently. Read the
top of `SKILL.md` for the hackathon ground rules (no fabricated data,
honest labelling) before you start.

```
SnappHackathon2026/
├── backend/                 Django 5.2 + DRF (SQLite dev database)
│   ├── config/              settings, urls, .env loader
│   ├── driveros/            driver-facing API (offers, feedback, staff)
│   ├── fleetdata/           imported dataset snapshots (/api/fleet/...)
│   └── mlengine/            ML + LLM engine (/api/ml/...)
│       ├── ml/              features.py, logistic.py (pure Python)
│       ├── services/        pipeline, offers, simulation, llm_agent
│       └── migrations/
├── presentation/            static dashboards (no build step)
│   ├── dashboard-live.html  ops console + ML Engine + Mobile views
│   └── data/                DriverOS_Full_Dataset.xlsx (source data)
├── mobile/                  DriverOS driver app (Flutter, RTL/Persian)
└── superapp_mobile/         Snapp superapp clone → handoff to mobile/
```

## 1. Setup

```bash
# backend
cd backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python manage.py migrate
python manage.py import_dataset ../presentation/data/DriverOS_Full_Dataset.xlsx
python manage.py runserver            # http://localhost:8000
# demo logins:  staff  a / a      driver  dev_driver / a
```

`backend/.env` (git-ignored) holds the LLM gateway credentials:

```
AI_API_BASE_URL=https://ai.snapp.tech/v1
AI_API_KEY=...
AI_API_MODEL=zai/glm-5.3-flash
```

`config/settings.py` loads it with a tiny `_load_dotenv()` helper (real
environment variables always win). Do **not** commit keys.

```bash
# dashboard — just open it
open presentation/dashboard-live.html     # backend must be running

# driver app
cd mobile && flutter pub get && flutter run
```

## 2. The data

`import_dataset` reads the xlsx (1,000 drivers × 9 sheets) and stores one
JSON document per driver in `fleetdata.DriverSnapshot(driver_id, data)`.
The document uses **compact single-word keys** (`id`, `city`, `st`,
`seg`, `cs`, `risk`, `score`, `last`, `to14`, `r30`, `rp30`, `comm`,
`net`, `wk`, `wst`, `pain`, `why`, `tix`, `pref`, `feas`, `time`,
`cost`, `fun`, …). `mlengine/ml/features.py` is the authoritative map
from those keys to model inputs — when you add a field, document it
there.

Money is always **Toman**, windows are the **last 30 days** unless
stated. Every number on every screen traces back to this dataset or is
labelled as a planning assumption.


## 3. The ML process, end to end

### 3.0 What kind of ML is this? (and what it is not)

**It is supervised learning, trained on labelled historical data — not
zero-shot, not a foundation model, not fine-tuning.**

| Question | Answer for this project |
|---|---|
| Paradigm | **Supervised binary classification** ("will this driver churn?") |
| Where does the knowledge come from? | The 1,000-row imported dataset itself: each driver is a labelled example (churned in the window = 1, active = 0) |
| Is it zero-shot? | **No.** Zero-shot means predicting with a model that was never trained on your task (like an LLM answering from its pre-training). Our model starts with random weights and *learns* from the labelled rows every time you press Train |
| Is it fine-tuning? | **No.** We train a small model from scratch; we never touch a pretrained network |
| Is it online learning? | **No.** Training is an offline batch job (all rows, fixed epochs). Nothing learns while the demo runs — a new model only appears when you retrain |
| What does a "prediction" actually compute? | Deterministic arithmetic: `p = sigmoid(w·x + b)` over the driver's standardised features. Same driver → same `p`, every time |
| Why logistic regression and not a neural net / XGBoost? | 961 usable rows × ~11 % positives is *small tabular data*. Logistic regression is the statistically sane choice here: hard to overfit, every weight is directly interpretable as "this pushes churn up/down", needs no ML dependencies, and trains in ~1 s in pure Python |
| What are the failure modes we guard against? | **Overfitting** → time-based holdout with reported metrics. **Class imbalance** (11 % positives) → balanced class weights + max-F1 threshold. **Leakage** (the dataset's own `score`/`risk`/idle-days would give the answer away) → excluded by policy and enforced by test |
| What it can NOT do | Causal claims ("this offer *causes* retention"), individual guarantees, or anything outside the 30-day churn window. The simulator's lift numbers are planning assumptions, not learned effects — the model ranks *who* to target; *how well an offer works* is an assumption, and the doc says so on screen |

**The LLM half of the project is a different paradigm entirely** — see
§5.0: there the model *is* zero-shot (it was never trained on our
churn task; we hand it instructions plus one driver brief at run time).

### 3.1 Pipeline overview

Pressing **Train** in the dashboard (or `POST /api/ml/train/`) runs
`mlengine/services/pipeline.py` in a background thread. A
`TrainingRun` row records everything the dashboard streams live:
stages, per-stage notes, a log, and the final metrics.

```
extract → features → train → evaluate → score → simulate
```

| Stage | What happens |
|---|---|
| **extract** | loads all `DriverSnapshot` documents |
| **features** | builds the supervised dataset (see 3.2) |
| **train** | fits the logistic model (see 3.3) |
| **evaluate** | holdout metrics; picks the operating threshold (see 3.4) |
| **score** | scores **every** driver, stores predictions on the `ModelVersion` |
| **simulate** | runs one auto-campaign against the new model (see 4.1) |

Because there is no Celery/redis in the demo stack, the thread writes
progress to the DB row and the dashboard polls `GET /api/ml/status/`
every 1.5 s. Tests call `pipeline.run_pipeline(run)` synchronously.

### 3.2 Feature engineering (`mlengine/ml/features.py`)

- **Label (`driver_label`)**: `1` = the driver is 14+ days without a
  completed trip (`cs='Churned'` / idle ≥ 14). `0` = active inside the
  window. **Blocked accounts are excluded** (a different problem).
- **Feature groups**: one-hot segment columns + numeric features
  (tenure, rides this/previous 30d, active days, earnings per hour,
  commission, ticket and pain-point counts, past churn episodes,
  feasibility rating, preferred incentive, …). The final count is
  printed in the stage note (currently 30).
- **Leakage rules (non-negotiable)**: the dataset's own risk fields and
  last-campaign outcome fields must never be inputs — `score`, `risk`,
  `last`, `to14`, `fun`, `cost`, `rec`/`recommended_action` are
  excluded and guarded by tests. If you add a feature that would leak,
  the tests will (and must) fail.
- `build_feature_row` returns the standardized-ready vector;
  `feature_names()` defines the column order the model stores.

### 3.3 The model (`mlengine/ml/logistic.py`)

A **from-scratch logistic regression** (no ML libraries in the demo
stack): batch gradient descent on standardized features, L2
regularization, fully deterministic (same data → same weights; guarded
by a test).

- `DEFAULT_HYPERPARAMS`: `learning_rate 0.1`, `epochs 600`, `l2 0.01`,
  `split_seed 42`, `test_share 0.25`, `class_weight 'balanced'`.
- **Time-based split** (`time_based_split`): older drivers train,
  newest quarter evaluates — mirrors production where you predict the
  future, not a random shuffle.
- **Class weighting**: churners are ~11 % of rows, so positive samples
  are up-weighted (`total / (2 × positives)`) or the model learns
  "nobody churns".
- Every trained model becomes a **`ModelVersion`** row: feature names,
  weights, means/stds, intercept, hyperparams, metrics (AUC, accuracy,
  precision, recall, **F1**, confusion, ROC curve points) and the
  predictions JSON: `[{driver_id, p, band, factors[3]}]`.
  `band`: **High ≥ 0.6**, **Medium ≥ 0.35**, else Low.
- **Versioning/rollback**: a new version is `active`, the previous one
  is flipped to `archived`. `POST /api/ml/models/<id>/rollback/` swaps
  statuses (never deletes) — scoring, simulation and the dashboard
  immediately use the rolled-back model.

**The training math, step by step** (this is all `logistic.fit` does):

1. **Standardise** every feature to `x' = (x − mean) / std` using
   train-set statistics (stored on the model; scoring reuses *these*
   numbers, never recomputed from the scoring batch).
2. Start from **zero weights** and zero intercept (`w = 0`, `b = 0`).
3. For 600 **epochs** (full passes over the training rows):
   - for every row compute the current opinion
     `pᵢ = sigmoid(b + Σⱼ wⱼ·x'ᵢⱼ)` where
     `sigmoid(z) = 1 / (1 + e^(−z))` squashes any number into (0, 1) —
     that is the churn probability;
   - measure how wrong it was: `errorᵢ = pᵢ − yᵢ` (probability minus
     the true 0/1 label), multiplied by the row's **class weight** so
     the ~11 % churners count as much as the majority;
   - accumulate the **gradient**: `∂/∂wⱼ = Σᵢ errorᵢ·x'ᵢⱼ` and
     `∂/∂b = Σᵢ errorᵢ`, plus the L2 term `2·l2·wⱼ` that keeps weights
     small and the model humble;
   - take one small step downhill:
     `wⱼ ← wⱼ − learning_rate × ∂/∂wⱼ`.
4. After 600 epochs the weights are the model. **No randomness anywhere
   in that loop** — that is why training is deterministic and why two
   runs on the same data produce identical weights (asserted by test).

**What inference computes** (stage 5, and every `/api/ml/scores/` call):
the same `sigmoid(b + Σ wⱼ·x'ⱼ)` with the driver's features standardised
by the stored means/stds; `p` is the probability the *model assigns* to
"this driver churns within the labelled window". The top
`|wⱼ·(x'ⱼ)|` terms become the per-driver "top factors" — the
explanation is literally the arithmetic that produced the number.

### 3.4 Evaluation and the operating point

Churn is imbalanced, so **0.5 is not the answer**. After training we
sweep thresholds 0.05–0.95 on the holdout and keep the **max-F1**
point (`logistic.best_threshold`), stored as
`hyperparams['operating_threshold']`. Typical live numbers on the
1,000-driver dataset: **AUC ≈ 0.96, F1 ≈ 0.72 @ p ≥ 0.75**
(precision 0.62, recall 0.87). Report all four metrics plus the
confusion matrix — never AUC alone.

### 3.5 Pressing Train — the full narrative

Concretely, when you press ▶ Train this happens:

1. `POST /api/ml/train/` creates a `TrainingRun` row (six pending
   stages) and spawns a background thread.
2. The thread loads all 1,000 driver documents and builds the labelled
   dataset: 961 usable rows (blocked excluded), 108 churners (~11 %),
   30 features.
3. Rows are split by time: oldest ~720 train, newest ~241 evaluate.
4. `logistic.fit` runs the gradient loop above (~1 s in pure Python).
5. The holdout is scored; AUC/precision/recall/F1/confusion are
   computed, the **best-F1 threshold** is chosen, and the ROC curve is
   stored point by point.
6. A `ModelVersion` (v_next, status `active`) is written with weights,
   standardisation, metrics, hyperparams and the threshold; the
   previous active model becomes `archived`.
7. Stage 5 re-scores **all** 961 drivers with the new model — every
   driver now has `p`, band and top factors.
8. Stage 6 runs one **auto-simulation** (medium+high, no budget cap) so
   the moment training finishes you see what the model would do with
   the budget — the same simulator you drive manually.
9. The dashboard poller picks up the finished run: metrics, ROC curve,
   feature weights and the new version appear without a page refresh.

If anything throws mid-pipeline the run flips to `failed`, the failing
stage is marked red, and the traceback tail lands in the run log the
dashboard shows.

### 3.6 Scoring and explainability

Stage 5 writes one prediction per driver: `p`, the band, and the **top
3 signed feature contributions** (`weight × (x − mean) / std`). The
dashboard renders these as "top factors" on the driver profile and the
ML Engine page — keep it that way; "the model says 85 %" without a
reason is not a demo answer.

### 3.7 What to touch for what

| You want to… | Edit |
|---|---|
| add/change a feature | `ml/features.py` (`feature_names`, `build_feature_row`) |
| tune training | `DEFAULT_HYPERPARAMS` in `ml/logistic.py` |
| add a metric | `logistic.evaluate` + display in `mlPipeline()` |
| change label rules | `driver_label` — update tests and the leakage list |
| retrain | dashboard ▶ Train, or `curl -X POST /api/ml/train/` |


## 4. Incentives, simulation and rollback

### 4.1 The offer catalog and the business guard
(`mlengine/services/offers.py`)

Eight offers, each answering specific driver needs
(`comm_zone`, `comm_vol`, `bonus`, `fuel`, `parts`, `carfix`,
`snapp_pay`, `call`). `evaluate_offer(driver, offer, p)` computes:

- `cost` — a planning function of the driver's own numbers (e.g. the
  commission-free zone costs `fare × trips × commission-rate`);
- `fit` — how many of the offer's need-tags match the driver's pains,
  churn reasons, tickets and preferences;
- `lift` — `(0.10 + 0.12 × min(fit, 2))`, × 0.3 when the driver left
  for another job (be honest: a job change is not fixable by a coupon);
- `value` — `p × lift × monthly commission` (what saving the driver is
  worth to the platform);
- **the guard**: `g1 = cost ≤ monthly commission` and
  `g2 = value ≥ cost`. An offer that fails is vetoed everywhere —
  dashboards, simulator, agents. Ordering is always
  **safe-first, then fit, then net value**.

### 4.2 The simulator (`mlengine/services/simulation.py`)

`run_simulation(documents, model_version, policy)` answers *"what if we
spent the budget the way the model says?"*:

- **policy**: `target` (`high` p≥0.6 / `medium_and_high` p≥0.35 /
  `all`), optional explicit `p_threshold`, optional `budget_cap`
  (Toman), and `use_llm` + `llm_id` for LLM offer-picking;
- picks the guard-safe offer per targeted driver (cheap-safe fallback
  when the top pick fails the guard);
- with `use_llm`: the offline rule engine decides for **all** targeted
  drivers instantly; a **remote provider is capped** (`REMOTE_LLM_CAP
  = 6`, 4 parallel workers, one retry after 1.5 s) so a live demo never
  hangs, and drivers the LLM could not answer fall back to the rule
  engine;
- compares against the **dataset's real last-30-day spend** (including
  the offers that paid drivers more than their monthly commission —
  that waste is the demo's headline);
- stores a `SimulationRun` (policy + per-driver `assignments` with
  `picked_by: rule | llm:<agent>`);
- `rollback_simulation(id)` flips `status` to `rolled_back`; rolled-back
  runs are excluded from `/api/ml/fleet-offers/` and the staff
  directory — the mobile app stops seeing them.

In the dashboard, **Apply** preselects the campaign's offers in the
action queue and stores a decision checkpoint in `localStorage`;
**Rollback** restores that checkpoint and calls the backend rollback.

## 5. The LLM process, end to end
(`mlengine/services/llm_agent.py`)

### 5.0 Yes — this half IS zero-shot. Here is exactly what that means

The LLM offer-driver is a fundamentally different paradigm from the
trained model in §3:

| Question | Answer for this project |
|---|---|
| Is the LLM zero-shot? | **Yes.** `glm-5.3-flash` was never trained on our churn task, never saw our dataset, and gets **no example answers** in the prompt — one instruction block plus one driver brief, and it must answer |
| Is it fine-tuned or RAG? | **No.** No weights are touched, no retrieval index, no embeddings — just an instruction prompt (in-context prompting). Swap the provider and the behaviour changes with zero retraining |
| Does it know anything about our drivers? | Only what is in the brief we send at call time. Outside that brief the model knows nothing about Snapp |
| Is its answer trustworthy on its own? | **No — and we treat it that way.** The LLM is a *proposer*; the deterministic business guard and the candidate list are the *authorities*. An answer proposing an unknown or unguarded offer is discarded and replaced by the rule engine (labelled `simulated`) |
| Why use an LLM at all then? | For the same reason a human ops person is useful: it reads the brief and articulates a *reasoned choice* in natural language ("only 'bonus' passes both guardrails and matches the cash preference…"), which a weight vector cannot do. It also occasionally proposes a different *valid* offer than the rule ranking — that contrast is part of the demo |
| What are the risks we engineer around? | Hallucinated offer ids (→ re-validation), invalid JSON from a reasoning model (→ tolerant parser + regex fallback), throttling/timeouts (→ retry + capped parallelism + labelled rule-engine fallback), prompt-injection via driver text (→ the brief carries structured fields only, and nothing the model says is ever executed or trusted without the guard) |

**So the architecture is two paradigms side by side:** a *trained,
calibrated, explainable* model decides **who** is at risk (§3), and a
*zero-shot, instructed, guard-checked* LLM decides **what to offer**
(§5) — with the rule engine as the always-available, deterministic
baseline for both, and every fallback honestly labelled.

### 5.1 The agent registry

`REGISTRY` defines every selectable offer-driver:

| id | label | needs |
|---|---|---|
| `local-rules` | Rule engine (offline) | nothing — always available |
| `snapp-glm` | Snapp AI · GLM 5.3 Flash | `AI_API_KEY` (+`AI_API_BASE_URL`, `AI_API_MODEL`) |
| `zai-glm` | Z.ai GLM | `ZAI_API_KEY`/`ZHIPUAI_API_KEY` |
| `openai-gpt-4o-mini` | OpenAI GPT-4o mini | `OPENAI_API_KEY` |
| `anthropic-claude-sonnet` | Anthropic Claude Sonnet | `ANTHROPIC_API_KEY` |
| `google-gemini-flash` | Google Gemini Flash | `GEMINI_API_KEY`/`GOOGLE_API_KEY` |

The Snapp gateway is **OpenAI-compatible**: `POST {base}/chat/completions`
with `model: AI_API_MODEL`, `max_tokens: 1400` (the model *reasons
before answering* — leave headroom or the content comes back empty) and
a 40 s timeout. `available` is derived from the env keys, so the UI
disables providers that are not configured.

### 5.2 The decision flow (`select_offer`)

1. **Brief** (`build_brief`) — a privacy-safe, non-identifying summary:
   city, segment, rides/idle days, monthly commission, preferred
   incentive and hours, target trips, pains with severity, recorded
   churn reasons, open tickets, past churn episodes, need tags. **No
   names, no phone numbers.**
2. **Candidates** — `evaluate_all_offers` already applied the guard;
   the LLM only ever sees offers that passed it.
3. **Provider call** — strict-JSON prompt (`offer_id`, `confidence`,
   `reasoning`), temperature 0.2.
4. **Re-validation** — the provider's `offer_id` must exist in the
   guard-checked candidate list; otherwise the answer is discarded.
5. **Fallbacks, always labelled** — no API key, gateway timeout
   (retried once after 1.5 s), or an unguarded pick → the deterministic
   rule engine answers and `simulated: true` is set. The UI renders a
   *simulated* badge. **Never invent provider output** (SKILL.md 6.3).
6. **Persistence** — every decision (except `persist=False` calls
   inside simulations) is written to `AgentDecision`: agent, model,
   offer, cost/value, guard verdict + notes, reasoning, confidence,
   churn probability, and the token accounting.

### 5.3 Token accounting (mandatory)

`_normalise_usage` maps every provider's shape into one dict —
OpenAI-style `usage.{prompt_tokens, completion_tokens, total_tokens}`
and `usage.cost.total_cost` (the Snapp gateway includes a cost object),
Anthropic `input/output_tokens`, Gemini `usageMetadata.*TokenCount`.
It is stored on `AgentDecision` (`prompt_tokens`, `completion_tokens`,
`total_tokens`, `latency_ms`) and surfaced:

- per answer in the dashboard agent panel (💡 total = prompt +
  completion, $ cost, latency);
- in the recent-decisions log (`… · 1,459 tok`);
- aggregated for simulations (`results.simulated.llm_tokens` with
  `calls` and total latency).

If you add a provider, extend `_normalise_usage` and keep this contract.

### 5.4 Robustness rules

- Parsing is **tolerant**: balanced-brace `json.loads` first, then a
  regex fallback that pulls `offer_id` / `confidence` / `reasoning`
  out of prose — the reasoning model sometimes wraps JSON in text.
- One retry per call (gateways throttle under parallel load); after
  that, labelled fallback.
- Remote providers are capped in simulations; per-driver asks are
  always allowed.


## 6. The API surface

### 6.1 ML engine — `/api/ml/…`

| Endpoint | Purpose |
|---|---|
| `GET status/` | training state, active model, agents, recent agent decisions (dashboard poller) |
| `POST train/` | start (or rejoin) a pipeline run |
| `GET features/` | engineered feature set + one worked example |
| `GET models/` · `POST models/<id>/rollback/` | version history / rollback |
| `GET scores/` | per-driver churn predictions from the active model |
| `POST simulate/` | run a campaign (`target`, `p_threshold`, `budget_cap`, `use_llm`, `llm_id`) |
| `GET simulations/` · `GET simulations/<id>/` | history (with/without assignments) |
| `POST simulations/<id>/rollback/` | mark a campaign undone |
| `GET agents/` | selectable LLM offer-drivers + availability |
| `POST agent/select-offer/` | one agent decision for one driver |
| `GET fleet-offers/` | ML offer per driver from the latest active simulation (mobile) |
| `GET driver-audit/?driver_id=` | **every** recorded ML/LLM action for one driver (mobile detail page) |

All of them are `PublicInDebugOrStaff`: open while `DEBUG=1` (the demo
dashboard is a static page), staff-only otherwise.

### 6.2 Cross-app joins

- `GET /api/v1/staff/drivers/` (staff-only) is **enriched** with the
  `ml` layer (p, band, chosen offer, cost/value, picked_by), the `llm`
  layer (agent, offer, guard, tokens) and `dataset_id` — joined by the
  driver's management-dataset snapshot id. The Flutter staff picker and
  the AI tab search and display these.
- `GET /api/fleet/snapshots/` is the raw catalog the dashboards and the
  Flutter fleet screen load (supports `city`, `risk`, `segment`,
  `min_score`, `max_days_idle`, `ordering`).


## 7. Frontends

### 7.1 Dashboard (`presentation/dashboard-live.html`)

Static HTML/CSS/JS, **no build step**, loaded straight into the
browser. Views: Command, Action Queue, Drivers, Offers,
**ML Engine** (pipeline streaming, metrics + ROC, simulator with LLM
picker, model versions/rollback, agent panel with embedded phone mock)
and **Mobile** (searchable feed of every queued/approved/campaign offer
as the driver app would show it).

- Decisions, picks and the ML campaign checkpoint persist in
  `localStorage` (`dos-dec2`, `dos-picked`, `dos-ml-policy`,
  `dos-ml-agent`, `dos-ml-applied`).
- A green console banner prints the **UI build stamp** — bump
  `UI_BUILD` whenever you change the file so testers can verify they
  are not on a stale cache.
- Errors never fail silently: `render()` is wrapped, every `dos.*`
  handler surfaces exceptions as a toast, and Approve auto-switches to
  the safest offer when the selected one fails the guard.

**Testing the dashboard**: `test/ml_harness.js` (Node) extracts the
`<script>` blocks, runs them in a `vm` context with a small DOM /
localStorage shim and the **real backend**, then asserts the ML view,
simulator, agent decision, apply/rollback and phone states. Keep it
green when you touch the file.

### 7.2 Driver app (`mobile/`, Flutter, Persian/RTL)

- Tabs: خانه, درآمد, طرح تشویقی, رشد, **هوش مصنوعی**, پروفایل.
- **AI tab**: staff sessions read the enriched staff directory; driver
  sessions join `/api/fleet/snapshots/` with `/api/ml/fleet-offers/`.
  Searchable (ids, cities, offer names, risk bands — English *and*
  Persian words «پیشنهاد»/«ایجنت»/«توکن») with database-driven filter
  dropdowns (city/offer/agent) + quick chips. Tapping a card pushes
  `AiDriverDetailScreen` — the full per-driver action trail from
  `GET /api/ml/driver-audit/`.
- Fleet insight screen (staff): search matches offer names too; tiles
  show a «پیشنهاد AI» chip with the churn percentage.
- All filtering/sorting is client-side over one fetched page — pure

## 8. Testing

```bash
# backend (104 tests; leakage + guard + endpoint + audit coverage)
cd backend && python manage.py test

# flutter app
cd mobile && flutter analyze && flutter test

# dashboard (Node harness against the running backend on :8000)
node test/ml_harness.js presentation/dashboard-live.html
```

Conventions:

- Backend tests build **synthetic** driver documents (`synthetic_driver`
  helper in `mlengine/tests.py`) — never fixtures copied from real data.
- HTTP tests use `APITestCase` + `force_login(staff)` because the test
  runner runs with `DEBUG=False`.
- Every new endpoint gets: happy path, empty state, and (where
  relevant) rollback/authorization tests.
- Every new ML behavior gets a leakage or determinism assertion if it
  can violate one.

## 9. House rules

1. **The backend is authoritative.** Clients never compute guard
   verdicts, eligibility or payouts — they display them.
2. **The business guard is sacred.** Cost ≤ monthly commission and
   expected value ≥ cost, enforced in `offers.py` and re-checked on
   every LLM answer.
3. **No leakage, no synthetic data in products.** Fixtures only in

## 10. Quick recipes

**Add an offer** → `OFFERS` in `mlengine/services/offers.py`
(`id`, need `tags`, a `cost(driver)` function, `card` text) — the
guard, simulator, agents and both frontends pick it up automatically.

**Add an LLM provider** → a `LLMDescriptor` in `llm_agent.REGISTRY`
(env keys decide availability), a branch in `_dispatch_provider`, and a
`_normalise_usage` case for its token shape. Add the fallback test.

**Add an ML feature** → `ml/features.py`, then retrain; check the
stage notes and the leakage test list.

**Serve ML data to a new client** → prefer `GET /api/ml/fleet-offers/`
(all drivers) and `GET /api/ml/driver-audit/?driver_id=` (one driver's
full trail); join by dataset id like the staff directory does.

**Demo checklist**: backend running → dashboard ▶ Train (watch the six
stages) → Simulator ▶ run with your LLM → Apply → ML Engine agent panel
(ask Snapp GLM, watch tokens) → Mobile tab → Flutter app هوش مصنوعی
tab → search "bonus" → open a card for the full breakdown.

   tests; real data only from the imported xlsx.
4. **Honesty labels everywhere**: simulated agent answers, planning
   assumptions (offer costs, lift), and the ×3,000 scale note must stay
   visible.
5. **Money in Toman**, windows in 30 days, churn at 14 idle days.
6. **Rollbacks are status flips, never deletions** — the audit trail
   (`AgentDecision`, `SimulationRun`, `ModelVersion`) is append-only.
7. **Token accounting is part of the feature**, not an afterthought.
8. Bump `UI_BUILD` in `dashboard-live.html` on dashboard changes.

  functions live in `fleet_query.dart` / `staff_query.dart` with unit
  tests.
