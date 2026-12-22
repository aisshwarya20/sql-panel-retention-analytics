-- 02 · Cohort retention by recruitment quarter
-- Business question: of the panelists we recruit, what share are still on
-- the panel 1, 3, 6, 12 and 18 months later, and is that improving?
--
-- Technique: CTEs, a VALUES list as an inline table, CROSS JOIN to build a
-- cohort x month grid, conditional aggregation to pivot months into columns.
-- A cell is only shown when EVERY panelist in the cohort has been observed
-- for that many months, so young cohorts are not unfairly flattered.

WITH params AS (
    SELECT '2025-06-30' AS cutoff                -- first day NOT in the data
),
cohort AS (
    SELECT panelist_id,
           recruit_date,
           exit_date,
           strftime('%Y', recruit_date) || '-Q' ||
           ((CAST(strftime('%m', recruit_date) AS INTEGER) + 2) / 3) AS cohort_quarter
    FROM panelists
),
offsets(m) AS (
    VALUES (1), (3), (6), (12), (18)
),
grid AS (
    SELECT c.cohort_quarter,
           c.panelist_id,
           o.m,
           -- still enrolled m months after recruitment?
           CASE WHEN c.exit_date IS NULL
                  OR c.exit_date > date(c.recruit_date, '+' || o.m || ' months')
                THEN 1 ELSE 0 END                                   AS retained,
           CASE WHEN date(c.recruit_date, '+' || o.m || ' months') <= p.cutoff
                THEN 1 ELSE 0 END                                   AS observable
    FROM cohort c
    CROSS JOIN offsets o
    CROSS JOIN params p
)
SELECT cohort_quarter,
       COUNT(DISTINCT panelist_id) AS recruits,
       CASE WHEN MIN(CASE WHEN m = 1  THEN observable END) = 1
            THEN ROUND(100.0 * AVG(CASE WHEN m = 1  THEN retained END), 1) END AS m1_pct,
       CASE WHEN MIN(CASE WHEN m = 3  THEN observable END) = 1
            THEN ROUND(100.0 * AVG(CASE WHEN m = 3  THEN retained END), 1) END AS m3_pct,
       CASE WHEN MIN(CASE WHEN m = 6  THEN observable END) = 1
            THEN ROUND(100.0 * AVG(CASE WHEN m = 6  THEN retained END), 1) END AS m6_pct,
       CASE WHEN MIN(CASE WHEN m = 12 THEN observable END) = 1
            THEN ROUND(100.0 * AVG(CASE WHEN m = 12 THEN retained END), 1) END AS m12_pct,
       CASE WHEN MIN(CASE WHEN m = 18 THEN observable END) = 1
            THEN ROUND(100.0 * AVG(CASE WHEN m = 18 THEN retained END), 1) END AS m18_pct
FROM grid
GROUP BY cohort_quarter
ORDER BY cohort_quarter;
