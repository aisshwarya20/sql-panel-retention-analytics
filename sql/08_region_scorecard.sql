-- 08 · Regional scorecard for the latest quarter (Apr-Jun 2025)
-- Business question: which regions need attention this quarter?
--
-- Technique: several CTEs each compute one KPI per region, joined
-- together; RANK() OVER orders regions by reporting rate and by churn.

WITH q AS (
    SELECT '2025-03-31' AS q_start, '2025-06-30' AS q_end
),
active_start AS (          -- enrolled on the first day of the quarter
    SELECT p.region_id, COUNT(*) AS active_at_start
    FROM panelists p, q
    WHERE p.recruit_date <= q.q_start
      AND (p.exit_date IS NULL OR p.exit_date > q.q_start)
    GROUP BY p.region_id
),
exits AS (
    SELECT p.region_id, COUNT(*) AS exits_in_quarter
    FROM panelists p, q
    WHERE p.exit_date > q.q_start AND p.exit_date < q.q_end
    GROUP BY p.region_id
),
reporting AS (
    SELECT p.region_id, AVG(r.reported) AS reporting_rate
    FROM weekly_reports r
    JOIN panelists p USING (panelist_id), q
    WHERE r.week_start >= q.q_start AND r.week_start < q.q_end
    GROUP BY p.region_id
),
cost AS (
    SELECT p.region_id, SUM(i.amount_cad) AS incentive_spend
    FROM incentive_payments i
    JOIN panelists p USING (panelist_id), q
    WHERE i.payment_date >= q.q_start AND i.payment_date < q.q_end
    GROUP BY p.region_id
)
SELECT g.region_name,
       a.active_at_start,
       COALESCE(e.exits_in_quarter, 0)                                   AS exits,
       ROUND(100.0 * COALESCE(e.exits_in_quarter, 0) / a.active_at_start, 1) AS quarterly_churn_pct,
       ROUND(100.0 * rp.reporting_rate, 1)                               AS reporting_rate_pct,
       ROUND(c.incentive_spend / a.active_at_start, 2)                   AS incentive_cad_per_panelist,
       RANK() OVER (ORDER BY 1.0 * COALESCE(e.exits_in_quarter, 0) / a.active_at_start DESC) AS churn_rank
FROM regions g
JOIN active_start a USING (region_id)
LEFT JOIN exits     e USING (region_id)
JOIN reporting      rp USING (region_id)
JOIN cost           c USING (region_id)
ORDER BY churn_rank;
