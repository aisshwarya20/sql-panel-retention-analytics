# Walkthrough: how this project was built, step by step

This file explains every step behind the project, in the order it was done, so you can rebuild it yourself, change it, and explain any part of it in an interview.

---

## Step 1 · Start from the business questions, not the data

A portfolio project is judged on whether it answers a question a manager would actually ask. The project is modelled on the work of a panel retention team at a media-measurement company, so the questions are the ones that team lives with:

1. How fast do new recruits drop out, and is that improving?
2. Who is most at risk?
3. Can we see a dropout coming?
4. Is the loyalty incentive worth its cost?
5. Which regions need attention now?

Every query in `sql/` maps to one of these. If a query doesn't answer a question, it doesn't belong in the project.

## Step 2 · Design the database (`sql/00_schema.sql`)

Five tables, the minimum needed to answer the questions:

| Table | Grain (one row per...) | Why it's needed |
|---|---|---|
| `regions` | region | lookup for the regional scorecard |
| `panelists` | recruited household | attributes (age band, device, channel) and the outcome (`exit_date`, `exit_reason`) |
| `weekly_reports` | panelist per week enrolled | the behaviour: did they report this week? |
| `incentive_payments` | payment | the cost side: what we paid, to whom, when |
| `support_contacts` | contact with the help desk | context on why people leave |

Design decisions worth being able to explain:

* **`exit_date` is NULL for active panelists.** That is the standard way to store "hasn't happened yet". Every query has to handle it (`exit_date IS NULL OR exit_date > ...`), which is exactly the kind of detail interviewers probe.
* **`weekly_reports` has a row for every expected week, including missed ones** (`reported = 0`). If only reported weeks were stored, you couldn't count missed weeks with a window function.
* **`week_number`** (1 = first week after recruitment) is stored as well as the calendar date, because tenure questions ("what happens in week 27?") are easier with it.
* **Indexes** on the join and filter columns (`week_start`, `panelist_id` + date) keep the window-function queries fast.

## Step 3 · Generate realistic synthetic data (`scripts/generate_data.py`)

Real panel data is confidential, so the project uses a simulation, and says so clearly in the README. Presenting synthetic data as real would be a serious mistake in an interview.

The script uses only Python's standard library and a fixed seed (`SEED = 42`), so everyone who runs it gets exactly the same database.

How the simulation works:

1. **Recruit 6,000 panelists** on Mondays between January 2023 and December 2024, with recruitment ramping up slightly over time. Each gets a region, age band, household size, recruitment channel and device type, drawn from fixed proportions (for example 45% meter, 35% app, 20% diary).
2. **Walk each panelist forward one week at a time** until they leave or the data cut-off (30 June 2025).
3. **At the start of each week, decide whether they leave.** The weekly risk starts at 0.85% and is multiplied up or down by:
   * channel (online 1.6×, referral 0.6×), device (diary 1.6×, meter 0.75×), age band (18-24 1.6×, 65+ 0.75×), household size
   * tenure (1.8× in weeks 1-8, 1.1× in weeks 9-26, 0.85× after)
   * missed weeks in a row (each consecutive missed week adds 1.2×, up to 4 weeks)
   * the loyalty bonus, which multiplies risk by 0.4 **only** if the panelist is in the bonus program, past week 27, and has reported in fewer than 75% of their last 8 weeks
4. **If they stay, decide whether they report that week.** The chance depends on device (meter 95%, app 88%, diary 80%), a small personal "diligence" trait, age, and whether they missed last week (habits stick).
5. **Pay incentives:** $10 monthly if they reported 3 of the last 4 weeks, $25 loyalty bonus at weeks 27, 40, 53 and so on for the half of panelists randomly placed in the program, and a $15 reactivation payment after two missed weeks.
6. **Log support contacts:** a small background rate, plus a higher chance in the weeks before someone leaves.

The point of building patterns in is that the SQL has something real to find, and that you can check the SQL found the right thing. For example, the simulation says the bonus does nothing for good reporters, and query 05 should (and does) find no significant effect for them.

Command:

```bash
python scripts/generate_data.py
```

Output: about 6,000 panelists, 273,000 weekly rows, 72,000 payments and 3,200 support contacts in `data/panel.db` (about 25 MB, so it's in `.gitignore` and rebuilt by the script instead of committed).

## Step 4 · Profile the data first (`01_data_profile.sql`)

Before any analysis, check row counts and date ranges. It catches broken loads early. Here it confirms recruitment runs to December 2024 and weekly reports run to the week of 23 June 2025.

## Step 5 · Cohort retention (`02_cohort_retention.sql`)

**Question:** of each quarter's recruits, what share is still on the panel 1, 3, 6, 12 and 18 months later?

How the query works, CTE by CTE:

1. `params` holds the cut-off date in one place.
2. `cohort` labels each panelist with their recruitment quarter (`2023-Q1` and so on) using `strftime`.
3. `offsets` is an inline table of the months to measure, written with `VALUES`.
4. `grid` cross-joins every panelist with every month offset and sets two flags: `retained` (still enrolled at that point) and `observable` (has that point already happened before the cut-off).
5. The final `SELECT` pivots months into columns with conditional aggregation (`AVG(CASE WHEN m = 6 THEN retained END)`), and only shows a cell when every panelist in the cohort is observable. That is why 2024 cohorts show a dash at month 18.

**Reading the output:** about 89% are still there after one month, 62-68% after six months, and roughly half after a year. The 2024 cohorts sit a few points below the 2023 ones at month 6 (62-65% against 66-68%), which is worth watching but not yet a trend.

**Interview point:** the "observable" rule is the difference between a correct cohort table and a misleading one. Without it, young cohorts look better than they are, because their members haven't had time to leave.

## Step 6 · Dropout drivers (`03_churn_drivers.sql`)

**Question:** which panelists are most likely to leave in their first six months?

1. `eligible` keeps only panelists recruited at least 182 days before the cut-off, so every one of them had a full six months to drop out or not, and flags whether they did.
2. `by_attribute` calculates the rate for each value of three attributes and stacks them with `UNION ALL`, so one table covers channel, device and age.
3. `overall` is the panel-wide rate; dividing by it gives **lift** (1.58 means 58% more likely than average).

**Reading the output:** device type has the biggest spread (diary 55.2% against meter 24.7%), then channel (online 45.9% against referral 19.7%), then age (18-24 51.4% against 65+ 26.1%).

## Step 7 · An early-warning signal (`04_compliance_leading_indicator.sql`)

**Question:** if a panelist's reporting slips, are they about to leave?

1. `rolling` uses a window function to calculate each panelist's reporting rate over the current and previous 3 weeks:
   `AVG(reported) OVER (PARTITION BY panelist_id ORDER BY week_start ROWS BETWEEN 3 PRECEDING AND CURRENT ROW)`.
   `PARTITION BY` restarts the calculation for each panelist; `ROWS BETWEEN` sets the window size.
2. `scored` looks forward from each week: did this panelist leave in the next 56 days? It drops weeks without a full 4-week history (week 4 onwards only) and weeks too close to the cut-off to see 8 weeks ahead.
3. The final `SELECT` groups the weeks into 4/4, 3/4, 2/4 and 0-1/4 reported, and compares each group's exit rate with the full reporters.

**Reading the output:** risk climbs steadily as reporting slips, up to 1.8 times for panelists who reported in 0-1 of the last 4 weeks. This is the basis for an automated alert.

## Step 8 · Does the loyalty bonus work? (`05_loyalty_bonus_effect.sql`)

**Question:** the $25 bonus is paid every 13 weeks from week 27 to everyone in the program. Does it reduce dropout?

This is set up like an A/B test:

1. `reached_27` keeps panelists who were still reporting in week 27 and whose first year ends before the cut-off.
2. `tiered` splits them by how well they reported in weeks 20-27: **High** (7-8 of 8 weeks) or **Slipping** (0-6).
3. `bonus` identifies who received the week-27 bonus. Program membership was random, so within each tier the bonus and no-bonus groups are comparable, just like test and control groups.
4. `outcomes` and `summary` calculate the dropout rate in weeks 28-52 for each group.
5. The final `SELECT` runs a **two-proportion z-test** directly in SQL:
   `z = (p_control − p_test) / sqrt(p_pooled × (1 − p_pooled) × (1/n_test + 1/n_control))`.
   A |z| above 1.96 means the difference is significant at the 5% level.

**Reading the output:** for slipping panelists the bonus cuts dropout from 27.6% to 19.6% (z = 2.48, significant). For high reporters the gap is 1.6 points (z = 0.98), which is within normal noise.

**Interview point:** the average effect across everyone would have looked small and mixed. Splitting by segment is what reveals that the bonus works, but only for one group.

## Step 9 · How much bonus money goes where it doesn't help (`06_redundant_bonus_spend.sql`)

1. `rolling` counts each panelist's reported weeks over the last 8 (`SUM(...) OVER (... ROWS BETWEEN 7 PRECEDING AND CURRENT ROW)`).
2. `bonus` joins every loyalty payment to the reporting record of the week it was paid (payments land on the Sunday, so `payment_date − 6 days` is that week's Monday).
3. The final `SELECT` totals spend per year and the share paid to panelists with 7+ of 8 weeks reported.

**Reading the output:** in 2024, $67,275 of $88,050 (76.4%) went to panelists who were already reporting well. Combined with query 05, that is the business case for targeting the bonus.

## Step 10 · Onboarding funnel (`07_onboarding_funnel.sql`)

1. `base` builds one row per panelist (recruited at least a year before the cut-off) with what they did in their first weeks.
2. `flags` turns that into 0/1 flags for five stages. Each stage requires the ones before it, so the funnel can only narrow.
3. `funnel` turns the flags into rows with `UNION ALL`.
4. `FIRST_VALUE()` gives the share of recruits reaching each stage; `LAG()` gives the share of the previous stage.

**Reading the output:** 94% report in their first two weeks and 70.3% are still on the panel at day 90, but only 47.4% make it to a year. The biggest single drop is between day 90 and day 365 (67.4% of day-90 panelists stay), even though risk per week is highest early on, because that stretch is much longer.

## Step 11 · Regional scorecard (`08_region_scorecard.sql`)

Each KPI (active panelists at the start of the quarter, exits, reporting rate, incentive spend) is calculated in its own CTE, then all are joined per region. `RANK() OVER (ORDER BY churn DESC)` ranks regions.

**Reading the output, honestly:** the simulation gives regions no real difference in risk, so the spread (7.1% to 10.2% quarterly churn) is pure noise. That is a useful lesson to state in an interview: before acting on a regional ranking, check whether the gaps are bigger than you'd expect by chance for groups that size.

## Step 12 · When does dropout happen? (`09_tenure_hazard.sql`)

1. `life` gives each panelist the last week they were seen and, if they left, the week they left.
2. `blocks` is a **recursive CTE** that generates the numbers 1 to 13 (13 four-week blocks = one year).
3. For each block, a panelist is **at risk** if they were still around at the start of it. Panelists who are still active only count for blocks they were fully observed in. This is called handling right-censoring, the core idea of survival analysis.
4. **Hazard** = exits in the block ÷ panelists at risk.

**Reading the output:** about 9% of panelists leave in each of the first two blocks, then the risk settles to 3-4% from week 29.

## Step 13 · Run everything and save the results (`scripts/run_queries.py`)

```bash
python scripts/run_queries.py --update-readme
```

The script runs every `sql/01-09` file, saves each result as CSV and as a Markdown table in `results/`, and pastes the Markdown tables into the README between the `<!-- result:... -->` markers. That way the README tables are always the real output of the real queries, never typed by hand.

## Step 14 · Make the charts (`scripts/make_charts.py`)

```bash
pip install -r requirements.txt
python scripts/make_charts.py
```

Three charts from the saved CSVs:

* a **heatmap** for cohort retention (one colour, light to dark, values written on each cell)
* a **diverging bar chart** of dropout lift, centred on 1.0 (orange above average, blue below)
* a **bar chart** of hazard by tenure, with the first 8 weeks highlighted

Each chart carries a "Synthetic data" note so it can't be mistaken for real data if someone copies the image.

## Step 15 · Check every number

Before finishing, the key figures were recalculated independently in pandas (for example 2023-Q1 month-12 retention = 54.9%, diary six-month dropout = 55.2%) and matched the SQL output exactly. Every number in the README's findings table was checked against the files in `results/`.

---

## How to talk about this project in an interview

A 30-second version:

> "I built a retention analysis for a simulated audience panel in SQL. Cohort and hazard tables showed most dropout happens in the first eight weeks. A rolling-window query showed missed reporting weeks predict dropout, which supports an early-warning alert. The most useful result came from treating the loyalty bonus like an A/B test: splitting by reporting tier showed it only reduced dropout for panelists who were already slipping, while about three quarters of the spend went to people it didn't help. That's the case for targeting it."

Questions you should be ready for:

* *Why only show cohort cells when everyone is observable?* Otherwise recent cohorts look better than they are.
* *Why is the bonus comparison fair?* Program membership was randomly assigned, so within each tier the groups only differ by the bonus.
* *What would you do with the regional scorecard?* Nothing yet: the gaps are within normal noise for those group sizes.
* *How would this change in Oracle or PostgreSQL?* Mostly the date functions (see the README's dialect note).

## Ideas to extend it yourself

1. Add a query for the most common `exit_reason` by device type.
2. Test whether support contacts in the last 4 weeks predict dropout (join `support_contacts` to `weekly_reports` with a date window).
3. Change the bonus effect in `generate_data.py` (the `h *= 0.40` line) and see whether query 05 still finds it. This is a good way to learn how sample size affects significance.
