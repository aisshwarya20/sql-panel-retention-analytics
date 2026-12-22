"""
Turn the saved query results (results/*.csv) into the README charts (images/).

Needs matplotlib (pip install matplotlib). Run after run_queries.py.
"""

import csv
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import LinearSegmentedColormap

ROOT = Path(__file__).resolve().parents[1]
RES, IMG = ROOT / "results", ROOT / "images"
IMG.mkdir(exist_ok=True)

TEXT, MUTED, GRID, BLUE, ORANGE = "#191919", "#666666", "#e6e6e6", "#257de0", "#f47230"
plt.rcParams.update({
    "font.size": 10, "text.color": TEXT, "axes.labelcolor": MUTED,
    "xtick.color": MUTED, "ytick.color": MUTED, "axes.edgecolor": GRID,
    "axes.spines.top": False, "axes.spines.right": False, "figure.dpi": 150,
})


def read(name):
    with open(RES / f"{name}.csv") as f:
        return list(csv.DictReader(f))


# 1. Cohort retention heatmap ------------------------------------------------
rows = read("02_cohort_retention")
cols = ["m1_pct", "m3_pct", "m6_pct", "m12_pct", "m18_pct"]
labels = ["Month 1", "Month 3", "Month 6", "Month 12", "Month 18"]
grid = [[float(r[c]) if r[c] else float("nan") for c in cols] for r in rows]
cmap = LinearSegmentedColormap.from_list("blue", ["#e8f1fc", "#9cc3f2", BLUE, "#0f4f99"])
cmap.set_bad("#f5f5f5")
fig, ax = plt.subplots(figsize=(7.5, 4.2))
im = ax.imshow(grid, cmap=cmap, vmin=35, vmax=95, aspect="auto")
for i, row in enumerate(grid):
    for j, v in enumerate(row):
        if v == v:  # not NaN
            ax.text(j, i, f"{v:.0f}%", ha="center", va="center",
                    color="white" if v > 60 else TEXT, fontsize=9)
ax.set_xticks(range(len(labels)), labels)
ax.set_yticks(range(len(rows)), [f"{r['cohort_quarter']}  (n={int(r['recruits']):,})" for r in rows])
ax.tick_params(length=0)
for s in ax.spines.values():
    s.set_visible(False)
ax.set_title("Share of recruits still on the panel, by recruitment quarter",
             loc="left", fontsize=11, color=TEXT)
fig.text(0.01, 0.01, "Synthetic data · grey = not enough time has passed to measure",
         color=MUTED, fontsize=8)
fig.tight_layout(rect=(0, 0.03, 1, 1))
fig.savefig(IMG / "cohort_retention_heatmap.png")
plt.close(fig)

# 2. Dropout lift by attribute -----------------------------------------------
rows = read("03_churn_drivers")
rows.sort(key=lambda r: (r["attribute"], -float(r["lift_vs_avg"])))
names = [f"{r['value']}" for r in rows]
lifts = [float(r["lift_vs_avg"]) for r in rows]
fig, ax = plt.subplots(figsize=(7.5, 5))
y = list(range(len(rows)))[::-1]
ax.barh(y, [l - 1 for l in lifts], left=1, height=0.6,
        color=[ORANGE if l > 1 else BLUE for l in lifts])
for yi, l, r in zip(y, lifts, rows):
    ax.text(l + (0.02 if l > 1 else -0.02), yi, f"{float(r['dropout_6m_pct']):.0f}%",
            va="center", ha="left" if l > 1 else "right", color=TEXT, fontsize=8)
ax.axvline(1, color=MUTED, lw=1)
ax.set_yticks(y, names)
ax.set_xlim(0.45, 1.75)
ax.set_xlabel("Six-month dropout rate relative to the panel average (1.0 = average)")
# attribute group labels
start = 0
for attr in ["Age band", "Device type", "Recruitment channel"]:
    n = sum(1 for r in rows if r["attribute"] == attr)
    ax.text(0.47, y[start], attr, ha="left", va="center", color=MUTED, fontsize=8, style="italic")
    start += n
ax.grid(axis="x", color=GRID, lw=0.8)
ax.set_axisbelow(True)
ax.set_title("Who drops out in the first six months? (labels = dropout rate)",
             loc="left", fontsize=11, color=TEXT)
fig.text(0.01, 0.01, "Synthetic data", color=MUTED, fontsize=8)
fig.tight_layout(rect=(0, 0.03, 1, 1))
fig.savefig(IMG / "dropout_drivers.png")
plt.close(fig)

# 3. Tenure hazard ------------------------------------------------------------
rows = read("09_tenure_hazard")
fig, ax = plt.subplots(figsize=(7.5, 3.6))
x = [int(r["tenure_block"]) for r in rows]
h = [float(r["hazard_pct"]) for r in rows]
ax.bar(x, h, width=0.7, color=[ORANGE if i <= 2 else BLUE for i in x])
for xi, hi in zip(x, h):
    ax.text(xi, hi + 0.15, f"{hi:.1f}", ha="center", fontsize=8, color=TEXT)
ax.set_xticks(x, [r["weeks"].replace("weeks ", "") for r in rows], fontsize=8)
ax.set_xlabel("Tenure (weeks since recruitment)")
ax.set_ylabel("% of at-risk panelists who leave")
ax.grid(axis="y", color=GRID, lw=0.8)
ax.set_axisbelow(True)
ax.set_title("Dropout risk is highest in the first 8 weeks", loc="left", fontsize=11, color=TEXT)
fig.text(0.01, 0.01, "Synthetic data", color=MUTED, fontsize=8)
fig.tight_layout(rect=(0, 0.03, 1, 1))
fig.savefig(IMG / "tenure_hazard.png")
plt.close(fig)

print("Charts written to images/")
