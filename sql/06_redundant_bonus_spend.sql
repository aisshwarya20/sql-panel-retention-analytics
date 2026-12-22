-- 06 · How much loyalty bonus money goes to panelists who did not need it?
-- Business question: if the bonus only changes behaviour for panelists
-- whose reporting is slipping (query 05), how much did we pay to
-- panelists who were already reporting well when the bonus went out?
--
-- Technique: rolling 8-week reporting rate (window function) joined to
-- each bonus payment on the matching week, then grouped by year.

WITH rolling AS (
    SELECT panelist_id,
           week_start,
           SUM(reported) OVER (
               PARTITION BY panelist_id ORDER BY week_start
               ROWS BETWEEN 7 PRECEDING AND CURRENT ROW
           ) AS reported_last_8
    FROM weekly_reports
),
bonus AS (
    SELECT i.payment_id,
           i.amount_cad,
           strftime('%Y', i.payment_date) AS pay_year,
           ro.reported_last_8
    FROM incentive_payments i
    JOIN rolling ro
      ON ro.panelist_id = i.panelist_id
     AND ro.week_start  = date(i.payment_date, '-6 days')   -- paid on the Sunday
    WHERE i.incentive_type = 'Loyalty Bonus'
)
SELECT pay_year,
       COUNT(*)                                                         AS bonuses_paid,
       ROUND(SUM(amount_cad), 0)                                        AS total_spend_cad,
       ROUND(SUM(CASE WHEN reported_last_8 >= 7 THEN amount_cad END), 0) AS spend_on_high_reporters_cad,
       ROUND(100.0 * SUM(CASE WHEN reported_last_8 >= 7 THEN amount_cad END)
             / SUM(amount_cad), 1)                                      AS pct_to_high_reporters
FROM bonus
GROUP BY pay_year
ORDER BY pay_year;
