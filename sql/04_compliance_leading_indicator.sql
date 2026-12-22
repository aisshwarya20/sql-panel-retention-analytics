-- 04 · Missed reporting weeks as an early warning signal
-- Business question: can we see a dropout coming? If a panelist's recent
-- reporting slips, how likely are they to leave in the next 8 weeks?
--
-- Technique: window functions over each panelist's weekly history.
--   * AVG(reported) OVER (... ROWS BETWEEN 3 PRECEDING AND CURRENT ROW)
--     gives a rolling 4-week reporting rate
--   * the outcome looks FORWARD: did the panelist exit within 56 days?
-- Only weeks with a full 4-week history and a full 8-week future are used.

WITH rolling AS (
    SELECT r.panelist_id,
           r.week_start,
           r.week_number,
           AVG(r.reported) OVER (
               PARTITION BY r.panelist_id
               ORDER BY r.week_start
               ROWS BETWEEN 3 PRECEDING AND CURRENT ROW
           ) AS compliance_4wk
    FROM weekly_reports r
),
scored AS (
    SELECT ro.*,
           CASE WHEN p.exit_date >  ro.week_start
                 AND p.exit_date <= date(ro.week_start, '+56 days')
                THEN 1 ELSE 0 END AS exits_next_8wk
    FROM rolling ro
    JOIN panelists p USING (panelist_id)
    WHERE ro.week_number >= 4
      AND date(ro.week_start, '+56 days') < '2025-06-30'
)
SELECT CASE CAST(ROUND(compliance_4wk * 4) AS INTEGER)
            WHEN 4 THEN '4 of 4 weeks'
            WHEN 3 THEN '3 of 4 weeks'
            WHEN 2 THEN '2 of 4 weeks'
            ELSE        '0-1 of 4 weeks' END        AS recent_reporting,
       COUNT(*)                                     AS panelist_weeks,
       ROUND(100.0 * AVG(exits_next_8wk), 2)        AS exit_next_8wk_pct,
       ROUND(AVG(exits_next_8wk) /
             (SELECT AVG(exits_next_8wk) FROM scored WHERE compliance_4wk = 1), 1)
                                                    AS risk_vs_full_reporters
FROM scored
GROUP BY recent_reporting
ORDER BY MIN(compliance_4wk) DESC;
