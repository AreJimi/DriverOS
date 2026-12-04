# DriverOS AI

Snapp hackathon project (Dec 2026): an AI co-pilot that predicts which drivers are about to churn (14 days without a completed trip) and recommends the cheapest retention action, with one business rule: **an incentive must never cost more than the driver's monthly commission to Snapp.**

Everything here is plain HTML, CSS and JavaScript. No server, no build step, no account needed.

**Live site:** 

> ⚠️ This repo is public and contains real driver sample data (`data.js`, `data/DriverOS_Full_Dataset.xlsx`).

## How to open

Click the live site link above, or open it offline:

1. Download the repo (green **Code** button → **Download ZIP**) and unzip it.
2. Double-click **`index.html`**. It links to every page.

Works fully offline: fonts and libraries (three.js, GSAP) are inside `assets/`.

## Files

| File | What it is |
|---|---|
| `index.html` | Home page with links to everything below. |
| `dashboard.html` | The operations console (English). Reads the drivers from `data.js`. Approve/decline decisions are saved in your browser. |
| `dashboard-live.html` | The same console, but driver data is fetched live from the backend API (`/api/fleet/snapshots/`), which imports the xlsx. Start the backend first: `cd ../backend && python manage.py runserver`. Includes the **ML Engine** view (see below). |

| `pitch/en.html` | Pitch deck, English. Scroll-driven, 3D particles, sound toggle. Best on a laptop or projector. |
| `pitch/fa.html` | Pitch deck, Persian (right-to-left). |
| `pitch/v1.html` | First version of the English pitch, kept for reference. |
| `data.js` | The 1,000-driver dataset the console uses. |
| `data/DriverOS_Full_Dataset.xlsx` | Full source dataset (1,000 drivers, 9 sheets). |

## ML Engine view (`dashboard-live.html` → "ML Engine" in the side rail)

The demo path for the project description — churn prediction, offer
matching, and incentive simulation — wired to the live backend:

1. **Churn model pipeline** — press *Train* and watch the stages stream
   (extract → features → train → evaluate → score → simulate). The model
   is a from-scratch logistic regression trained on the 1,000-driver
   dataset with a time-based split and no leakage (the dataset's own
   `score`/`risk`/idle-days and last-campaign fields are excluded from
   the inputs). Holdout AUC ≈ 0.96, F1 ≈ 0.72 at the auto-selected
   operating point.
2. **What the model learned** — ROC curve and the top feature weights
   (red pushes churn up, green pulls it down).
3. **Campaign simulator** — pick a target group (high risk / medium+high
   / all / custom cutoff), an optional budget cap, and the LLM offer
   picker, then run a what-if campaign. It compares against what the
   dataset says was actually spent in the last 30 days (including the
   offers that paid more than a driver's monthly commission).
4. **Apply / Rollback** — *Apply* preselects the campaign's offers in
   the action queue; *Rollback* restores the pre-ML plan and marks the
   backend simulation rolled back. Model versions can be rolled back
   too, which re-activates the older model for scoring.
5. **LLM offer driver** — select an agent (offline rule engine, **Snapp
   AI gateway running `zai/glm-5.3-flash`** from `backend/.env`, Z.ai
   GLM, OpenAI, Anthropic, Gemini), give it one driver's privacy-safe
   brief, and watch it pick an offer. Every answer is re-validated by
   the business guard and logged **with its token cost** — prompt,
   completion and total tokens, USD cost and latency appear next to
   each answer, in the recent-decisions log, and aggregated for
   simulated campaigns. Without an API key (or if the gateway
   throttles) the local rule engine answers and the response is
   clearly labelled *simulated*.

Backend endpoints live under `/api/ml/` (see `backend/mlengine/`):
`status/`, `train/`, `features/`, `models/`, `models/<id>/rollback/`,
`scores/`, `simulate/`, `simulations/`, `simulations/<id>/rollback/`,
`agents/`, `agent/select-offer/`. Tests: `python manage.py test mlengine`.

| `assets/` | Fonts and JavaScript libraries, so nothing loads from the internet. |
| `tools/make_standalone.py` | Rebuilds the pages from updated source files: `python3 tools/make_standalone.py <folder-with-sources>` |

All numbers in the pitch trace back to the Excel file, scaled ×3,000 (1,000-driver sample → 3M active drivers). Offer costs and lift figures are labelled assumptions.

Team: Fariba (product / presentation), Ali (dev), Reyhaneh & Arshia (data, customer service).

