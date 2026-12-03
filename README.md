# DriverOS AI

Snapp hackathon project (Dec 2026): an AI co-pilot that predicts which drivers are about to churn (14 days without a
completed trip) and recommends the cheapest retention action, with one business rule: **an incentive must never cost
more than the driver's monthly commission to Snapp.**

Everything here is plain HTML, CSS and JavaScript. No server, no build step, no account needed.

**Live site:**

> ⚠️ This repo is public and contains real driver sample data (`data.js`, `data/DriverOS_Full_Dataset.xlsx`).

## How to open

Click the live site link above, or open it offline:

1. Download the repo (green **Code** button → **Download ZIP**) and unzip it.
2. Double-click **`index.html`**. It links to every page.

Works fully offline: fonts and libraries (three.js, GSAP) are inside `assets/`.

## Files

| File                              | What it is                                                                                                               |
|-----------------------------------|--------------------------------------------------------------------------------------------------------------------------|
| `index.html`                      | Home page with links to everything below.                                                                                |
| `dashboard.html`                  | The operations console (English). Reads the drivers from `data.js`. Approve/decline decisions are saved in your browser. |
| `pitch/en.html`                   | Pitch deck, English. Scroll-driven, 3D particles, sound toggle. Best on a laptop or projector.                           |
| `pitch/fa.html`                   | Pitch deck, Persian (right-to-left).                                                                                     |
| `pitch/v1.html`                   | First version of the English pitch, kept for reference.                                                                  |
| `data.js`                         | The 1,000-driver dataset the console uses.                                                                               |
| `data/DriverOS_Full_Dataset.xlsx` | Full source dataset (1,000 drivers, 9 sheets).                                                                           |
| `assets/`                         | Fonts and JavaScript libraries, so nothing loads from the internet.                                                      |
| `tools/make_standalone.py`        | Rebuilds the pages from updated source files: `python3 tools/make_standalone.py <folder-with-sources>`                   |

All numbers in the pitch trace back to the Excel file, scaled ×3,000 (1,000-driver sample → 3M active drivers). Offer
costs and lift figures are labelled assumptions.

Team: Fariba (product / presentation), Ali (dev), Reyhaneh & Arshia (data, customer service).