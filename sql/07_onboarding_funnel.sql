-- 07 · Onboarding funnel
-- Business question: where in the first year do we lose new panelists?
--
-- Technique: one row per panelist with a 0/1 flag per stage (CTE with
-- correlated aggregates), then UNION ALL to turn the flags into funnel
-- rows, and LAG() to compare each stage with the one before it.
-- Only panelists recruited at least 365 days before the cut-off.

WITH base AS (
    SELECT p.panelist_id,
           p.recruit_date,
           p.exit_date,
           MAX(CASE WHEN r.week_number <= 2 AND r.reported = 1 THEN 1 ELSE 0 END) AS reported_wk1_2,
           SUM(CASE WHEN r.week_number <= 4 THEN r.reported ELSE 0 END)           AS reports_first_4
    FROM panelists p
    LEFT JOIN weekly_reports r ON r.panelist_id = p.panelist_id
    WHERE date(p.recruit_date, '+365 days') <= '2025-06-30'
    GROUP BY p.panelist_id
),
flags AS (
    SELECT panelist_id,
           1                                                                         AS s1,
           reported_wk1_2                                                            AS s2,
           CASE WHEN reported_wk1_2 = 1 AND reports_first_4 >= 3 THEN 1 ELSE 0 END  AS s3,
           CASE WHEN reported_wk1_2 = 1 AND reports_first_4 >= 3
                 AND (exit_date IS NULL OR exit_date > date(recruit_date, '+90 days'))
                THEN 1 ELSE 0 END                                                    AS s4,
           CASE WHEN reported_wk1_2 = 1 AND reports_first_4 >= 3
                 AND (exit_date IS NULL OR exit_date > date(recruit_date, '+365 days'))
                THEN 1 ELSE 0 END                                                    AS s5
    FROM base
),
funnel AS (
    SELECT 1 AS step, 'Recruited'                         AS stage, SUM(s1) AS panelists FROM flags
    UNION ALL SELECT 2, 'Reported in week 1 or 2',              SUM(s2) FROM flags
    UNION ALL SELECT 3, 'Reported 3+ of first 4 weeks',         SUM(s3) FROM flags
    UNION ALL SELECT 4, 'Still on panel at day 90',             SUM(s4) FROM flags
    UNION ALL SELECT 5, 'Still on panel at day 365',            SUM(s5) FROM flags
)
SELECT step,
       stage,
       panelists,
       ROUND(100.0 * panelists / FIRST_VALUE(panelists) OVER (ORDER BY step), 1) AS pct_of_recruited,
       ROUND(100.0 * panelists / LAG(panelists) OVER (ORDER BY step), 1)         AS pct_of_previous_step
FROM funnel
ORDER BY step;
