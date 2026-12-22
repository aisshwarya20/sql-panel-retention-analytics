# Panel Retention Analytics in SQL

**Why do members of an audience-measurement panel drop out, can we see it coming, and is the loyalty bonus money well spent?**

Nine SQL analyses on a 270,000-row panel database: cohort retention, dropout drivers, an early-warning signal, an incentive test with a significance check, an onboarding funnel, a regional scorecard and a tenure hazard table.

> **About the data:** everything in this repository is **synthetic**. `scripts/generate_data.py` simulates a fictional panel ("Lakeshore Audience Panel") with a fixed random seed. No real company, panelist or survey data is used. The simulation deliberately contains realistic retention patterns so the SQL has something real to find; see [WALKTHROUGH.md](WALKTHROUGH.md) for exactly how.

---

## The business problem

A media-measurement company pays households to report their TV, radio and streaming use every week. Every panelist who leaves has to be replaced by a new recruit, which costs far more than keeping the existing one. The panel operations team asked five questions:

1. How quickly do new recruits drop out, and is it getting better or worse?
2. Which kinds of panelists are most at risk?
3. Can we spot a dropout before it happens?
4. Does the quarterly $25 loyalty bonus actually keep people, and for whom?
5. Which regions need attention this quarter?

## Key findings

| # | Finding | Evidence |
|---|---|---|
| 1 | **The first 8 weeks are the danger zone.** About 9% of at-risk panelists leave in each of the first two 4-week blocks, against 3-4% once they pass week 28. Fewer than half of recruits (47.4%) are still on the panel after a year. | Queries 07, 09 |
| 2 | **Device and channel matter more than demographics.** Diary panelists drop out at 55.2% in six months against 24.7% for meter panelists. Online recruits drop out at 45.9%, referrals at 19.7%. | Query 03 |
| 3 | **Missed weeks are an early warning.** Panelists who reported in only 0-1 of their last 4 weeks are 1.8 times as likely to leave in the next 8 weeks (12.6% against 7.1%). | Query 04 |
| 4 | **The loyalty bonus only works for panelists who are slipping.** For them it cuts dropout from 27.6% to 19.6% (z = 2.48, significant at 5%). For panelists already reporting well the gap is 1.6 points (z = 0.98, not significant). | Query 05 |
| 5 | **About three quarters of bonus spend goes to the group it doesn't help:** $67,275 of $88,050 in 2024. | Query 06 |

**Recommendations**

* Pay the loyalty bonus only to panelists whose reporting has slipped, instead of everyone in the program. On 2024 numbers that frees up roughly $67K a year to spend elsewhere.
* Trigger outreach when a panelist misses 2 or more of their last 4 weeks, and run a structured check-in during the first 8 weeks.
* Shift recruitment toward referrals and move diary households onto meters where possible.

![Cohort retention heatmap](images/cohort_retention_heatmap.png)

![Six-month dropout by attribute](images/dropout_drivers.png)

![Dropout risk by tenure](images/tenure_hazard.png)

---

## Data model

```mermaid
erDiagram
    regions ||--o{ panelists : "lives in"
    panelists ||--o{ weekly_reports : "reports"
    panelists ||--o{ incentive_payments : "is paid"
    panelists ||--o{ support_contacts : "contacts"
    panelists {
        int panelist_id PK
        date recruit_date
        int region_id FK
        text age_band
        int household_size
        text recruitment_channel
        text device_type
        date exit_date
        text exit_reason
    }
    weekly_reports {
        int panelist_id FK
        date week_start
        int week_number
        int reported
        int minutes_logged
    }
    incentive_payments {
        int payment_id PK
        int panelist_id FK
        date payment_date
        text incentive_type
        real amount_cad
    }
    support_contacts {
        int contact_id PK
        int panelist_id FK
        date contact_date
        text reason
    }
    regions {
        int region_id PK
        text region_name
        text province
    }
```

6,000 panelists recruited January 2023 to December 2024, observed weekly until 30 June 2025. Full DDL: [`sql/00_schema.sql`](sql/00_schema.sql).

## How to run it

Needs Python 3.11 or later (for SQLite 3.35+ with `sqrt()`, used in query 05). No database server.

```bash
git clone <this repo>
cd sql-panel-retention-analytics
python scripts/generate_data.py                 # builds data/panel.db (about 2 seconds)
python scripts/run_queries.py --update-readme   # runs sql/01-09, writes results/, refreshes the tables below
pip install -r requirements.txt                 # only for the charts
python scripts/make_charts.py                   # writes images/
```

You can also open `data/panel.db` in [DB Browser for SQLite](https://sqlitebrowser.org/) or DBeaver and run any `.sql` file directly.

## Query results

Every table below was produced by `scripts/run_queries.py` from the SQL file named in its heading. Each file opens with the business question and the technique it uses.

### 01 · Data profile · [`sql/01_data_profile.sql`](sql/01_data_profile.sql)
<!-- result:01_data_profile -->
| table_name | row_count | first_date | last_date |
|---|---|---|---|
| panelists | 6,000 | 2023-01-02 | 2024-12-23 |
| weekly_reports | 272,619 | 2023-01-02 | 2025-06-23 |
| incentive_payments | 71,632 | 2023-01-15 | 2025-06-29 |
| support_contacts | 3,203 | 2023-01-02 | 2025-06-29 |
<!-- /result -->

### 02 · Cohort retention by recruitment quarter · [`sql/02_cohort_retention.sql`](sql/02_cohort_retention.sql)
CTEs, an inline `VALUES` table, a cohort-by-month grid and conditional aggregation. A dash means that cohort hasn't been on the panel long enough to measure.
<!-- result:02_cohort_retention -->
| cohort_quarter | recruits | m1_pct | m3_pct | m6_pct | m12_pct | m18_pct |
|---|---|---|---|---|---|---|
| 2023-Q1 | 621 | 91.5 | 79.1 | 67.1 | 54.9 | 46.5 |
| 2023-Q2 | 672 | 89.1 | 76.8 | 66.5 | 51.2 | 40.8 |
| 2023-Q3 | 670 | 89.7 | 77.9 | 66 | 52.7 | 41.3 |
| 2023-Q4 | 743 | 89.5 | 78.6 | 67.6 | 53.4 | 43.5 |
| 2024-Q1 | 807 | 88.6 | 73.7 | 62.1 | 49.9 | – |
| 2024-Q2 | 793 | 88.8 | 76.7 | 65.4 | 51.6 | – |
| 2024-Q3 | 887 | 87.6 | 76.1 | 63.8 | – | – |
| 2024-Q4 | 807 | 88.6 | 76.2 | 63.9 | – | – |
<!-- /result -->

### 03 · Six-month dropout drivers · [`sql/03_churn_drivers.sql`](sql/03_churn_drivers.sql)
`UNION ALL` across attributes, lift against the overall rate.
<!-- result:03_churn_drivers -->
| attribute | value | panelists | dropout_6m_pct | lift_vs_avg |
|---|---|---|---|---|
| Age band | 18-24 | 733 | 51.4 | 1.47 |
| Age band | 25-34 | 1,326 | 39.1 | 1.12 |
| Age band | 35-44 | 1,302 | 34 | 0.97 |
| Age band | 45-54 | 1,123 | 30 | 0.86 |
| Age band | 55-64 | 797 | 29.4 | 0.84 |
| Age band | 65+ | 719 | 26.1 | 0.75 |
| Device type | Diary | 1,191 | 55.2 | 1.58 |
| Device type | App | 2,023 | 37.2 | 1.06 |
| Device type | Meter | 2,786 | 24.7 | 0.71 |
| Recruitment channel | Online | 2,135 | 45.9 | 1.31 |
| Recruitment channel | Phone | 1,763 | 31.9 | 0.91 |
| Recruitment channel | Mail | 1,194 | 31.4 | 0.9 |
| Recruitment channel | Referral | 908 | 19.7 | 0.56 |
<!-- /result -->

### 04 · Missed weeks as an early warning · [`sql/04_compliance_leading_indicator.sql`](sql/04_compliance_leading_indicator.sql)
Rolling 4-week window (`ROWS BETWEEN 3 PRECEDING AND CURRENT ROW`) and a forward-looking 8-week outcome.
<!-- result:04_compliance_leading_indicator -->
| recent_reporting | panelist_weeks | exit_next_8wk_pct | risk_vs_full_reporters |
|---|---|---|---|
| 4 of 4 weeks | 158,011 | 7.08 | 1 |
| 3 of 4 weeks | 51,505 | 9.29 | 1.3 |
| 2 of 4 weeks | 19,106 | 10.29 | 1.5 |
| 0-1 of 4 weeks | 4,645 | 12.62 | 1.8 |
<!-- /result -->

### 05 · Loyalty bonus effect, with a significance test · [`sql/05_loyalty_bonus_effect.sql`](sql/05_loyalty_bonus_effect.sql)
Bonus membership was randomly assigned, so within each reporting tier this is a fair comparison. Two-proportion z-test written in SQL; |z| > 1.96 is significant at the 5% level.
<!-- result:05_loyalty_bonus_effect -->
| reporting_tier | panelists_bonus | dropout_bonus_pct | panelists_no_bonus | dropout_no_bonus_pct | gap_pts | z_score |
|---|---|---|---|---|---|---|
| High (7-8 of 8 weeks) | 1,114 | 17.7 | 1,061 | 19.3 | 1.6 | 0.98 |
| Slipping (0-6 of 8 weeks) | 337 | 19.6 | 359 | 27.6 | 8 | 2.48 |
<!-- /result -->

### 06 · Bonus spend on panelists who were already reporting well · [`sql/06_redundant_bonus_spend.sql`](sql/06_redundant_bonus_spend.sql)
Rolling 8-week reporting count joined to each payment. 2023 is small because bonuses start at week 27; 2025 covers January to June only.
<!-- result:06_redundant_bonus_spend -->
| pay_year | bonuses_paid | total_spend_cad | spend_on_high_reporters_cad | pct_to_high_reporters |
|---|---|---|---|---|
| 2023 | 618 | 15,450 | 11,875 | 76.9 |
| 2024 | 3,522 | 88,050 | 67,275 | 76.4 |
| 2025 | 2,807 | 70,175 | 52,525 | 74.8 |
<!-- /result -->

### 07 · Onboarding funnel · [`sql/07_onboarding_funnel.sql`](sql/07_onboarding_funnel.sql)
Stage flags, `FIRST_VALUE()` and `LAG()` for conversion rates. Panelists recruited at least a year before the cut-off.
<!-- result:07_onboarding_funnel -->
| step | stage | panelists | pct_of_recruited | pct_of_previous_step |
|---|---|---|---|---|
| 1 | Recruited | 4,306 | 100 | – |
| 2 | Reported in week 1 or 2 | 4,047 | 94 | 94 |
| 3 | Reported 3+ of first 4 weeks | 3,559 | 82.7 | 87.9 |
| 4 | Still on panel at day 90 | 3,029 | 70.3 | 85.1 |
| 5 | Still on panel at day 365 | 2,041 | 47.4 | 67.4 |
<!-- /result -->

### 08 · Regional scorecard, April to June 2025 · [`sql/08_region_scorecard.sql`](sql/08_region_scorecard.sql)
Multiple KPI CTEs joined per region, `RANK()` by churn. The simulation gives regions no real difference in risk, so the gaps here (about 3 points) show the normal noise you should expect for regions of 200-900 panelists before acting on a ranking.
<!-- result:08_region_scorecard -->
| region_name | active_at_start | exits | quarterly_churn_pct | reporting_rate_pct | incentive_cad_per_panelist | churn_rank |
|---|---|---|---|---|---|---|
| Montreal | 558 | 57 | 10.2 | 89.1 | 43.83 | 1 |
| Calgary | 349 | 33 | 9.5 | 89.1 | 42.77 | 2 |
| Toronto | 899 | 82 | 9.1 | 89 | 44.99 | 3 |
| Winnipeg | 232 | 18 | 7.8 | 88.3 | 45.17 | 4 |
| Vancouver | 459 | 35 | 7.6 | 89.1 | 43.07 | 5 |
| Ottawa | 257 | 19 | 7.4 | 88.7 | 43.54 | 6 |
| Halifax | 211 | 15 | 7.1 | 88 | 42.58 | 7 |
<!-- /result -->

### 09 · Dropout hazard by tenure · [`sql/09_tenure_hazard.sql`](sql/09_tenure_hazard.sql)
Recursive CTE for the tenure blocks and a survival-style at-risk count that handles panelists who are still active (right-censoring).
<!-- result:09_tenure_hazard -->
| tenure_block | weeks | at_risk | exits | hazard_pct |
|---|---|---|---|---|
| 1 | weeks 1-4 | 6,000 | 543 | 9.05 |
| 2 | weeks 5-8 | 5,457 | 475 | 8.7 |
| 3 | weeks 9-12 | 4,982 | 249 | 5 |
| 4 | weeks 13-16 | 4,733 | 243 | 5.13 |
| 5 | weeks 17-20 | 4,490 | 257 | 5.72 |
| 6 | weeks 21-24 | 4,233 | 194 | 4.58 |
| 7 | weeks 25-28 | 3,988 | 171 | 4.29 |
| 8 | weeks 29-32 | 3,649 | 129 | 3.54 |
| 9 | weeks 33-36 | 3,361 | 126 | 3.75 |
| 10 | weeks 37-40 | 3,091 | 111 | 3.59 |
| 11 | weeks 41-44 | 2,837 | 103 | 3.63 |
| 12 | weeks 45-48 | 2,598 | 94 | 3.62 |
| 13 | weeks 49-52 | 2,374 | 70 | 2.95 |
<!-- /result -->

---

## SQL techniques used

| Technique | Where |
|---|---|
| Common table expressions (multi-step) | every query |
| Window functions: `AVG/SUM() OVER (ROWS BETWEEN ...)`, `LAG`, `FIRST_VALUE`, `RANK` | 04, 06, 07, 08 |
| Recursive CTE | 09 |
| Conditional aggregation / pivoting | 02, 05, 07 |
| Cohort and survival (hazard) analysis with censoring | 02, 09 |
| Statistical test (two-proportion z-test) in SQL | 05 |
| Date arithmetic (`date()`, `julianday()`, `strftime()`) | 02, 03, 05, 07, 08 |

## Repository layout

```
sql-panel-retention-analytics/
├── README.md
├── WALKTHROUGH.md            step-by-step build log and explanation of every query
├── sql/
│   ├── 00_schema.sql         tables, keys, indexes
│   └── 01-09_*.sql           one analysis per file
├── scripts/
│   ├── generate_data.py      synthetic data simulation (standard library, seed 42)
│   ├── run_queries.py        runs every query, saves results/, updates this README
│   └── make_charts.py        charts for this README (matplotlib)
├── results/                  CSV and Markdown output of every query
├── images/                   charts
└── data/                     panel.db is created here (not committed)
```

## A note on the SQL dialect

The queries are written for SQLite, which runs anywhere without a server. Moving them to PostgreSQL or Oracle mainly means changing the date functions, for example `date(x, '+182 days')` becomes `x + INTERVAL '182 days'` in PostgreSQL or `x + 182` in Oracle, and `strftime('%Y', x)` becomes `EXTRACT(YEAR FROM x)`.
