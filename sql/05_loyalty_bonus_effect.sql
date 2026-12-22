-- 05 · Does the quarterly loyalty bonus keep panelists?
-- Business question: panelists in the loyalty program get $25 every 13
-- weeks from week 27. Does it reduce dropout, and for whom?
--
-- Design: take everyone who reached week 27 and whose week 52 is inside
-- the data. Split them by (a) whether they got the week-27 bonus and
-- (b) how well they were reporting in weeks 20-27. Compare dropout in
-- weeks 28-52. Program membership was assigned at random, so the
-- comparison inside each reporting tier is a fair test.

WITH reached_27 AS (
    SELECT p.panelist_id, p.recruit_date, p.exit_date
    FROM panelists p
    JOIN weekly_reports r
      ON r.panelist_id = p.panelist_id AND r.week_number = 27
    WHERE date(p.recruit_date, '+364 days') <= '2025-06-30'
),
tiered AS (
    SELECT t.panelist_id,
           CASE WHEN SUM(r.reported) >= 7 THEN 'High (7-8 of 8 weeks)'
                ELSE 'Slipping (0-6 of 8 weeks)' END              AS reporting_tier
    FROM reached_27 t
    JOIN weekly_reports r
      ON r.panelist_id = t.panelist_id AND r.week_number BETWEEN 20 AND 27
    GROUP BY t.panelist_id
),
bonus AS (
    SELECT DISTINCT r.panelist_id
    FROM reached_27 r
    JOIN incentive_payments i
      ON i.panelist_id = r.panelist_id
     AND i.incentive_type = 'Loyalty Bonus'
     AND i.payment_date = date(r.recruit_date, '+188 days')   -- end of week 27
),
outcomes AS (
    SELECT tr.reporting_tier,
           CASE WHEN b.panelist_id IS NOT NULL THEN 1 ELSE 0 END             AS got_bonus,
           CASE WHEN r.exit_date IS NOT NULL
                 AND r.exit_date <= date(r.recruit_date, '+357 days')        -- exited by the start of week 52
                THEN 1.0 ELSE 0 END                                         AS dropped
    FROM reached_27 r
    JOIN tiered tr USING (panelist_id)
    LEFT JOIN bonus b USING (panelist_id)
),
summary AS (
    SELECT reporting_tier,
           SUM(got_bonus)                                         AS n_bonus,
           AVG(CASE WHEN got_bonus = 1 THEN dropped END)          AS p_bonus,
           SUM(1 - got_bonus)                                     AS n_none,
           AVG(CASE WHEN got_bonus = 0 THEN dropped END)          AS p_none,
           AVG(dropped)                                           AS p_pool
    FROM outcomes
    GROUP BY reporting_tier
)
-- Two-proportion z-test: |z| > 1.96 means the gap is significant at the 5% level.
-- sqrt() needs SQLite 3.35+ built with math functions (Python 3.11+ has it).
SELECT reporting_tier,
       n_bonus                                   AS panelists_bonus,
       ROUND(100 * p_bonus, 1)                   AS dropout_bonus_pct,
       n_none                                    AS panelists_no_bonus,
       ROUND(100 * p_none, 1)                    AS dropout_no_bonus_pct,
       ROUND(100 * (p_none - p_bonus), 1)        AS gap_pts,
       ROUND((p_none - p_bonus) /
             sqrt(p_pool * (1 - p_pool) * (1.0 / n_bonus + 1.0 / n_none)), 2) AS z_score
FROM summary
ORDER BY reporting_tier;
