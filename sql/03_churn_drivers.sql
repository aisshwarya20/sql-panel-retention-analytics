-- 03 · Six-month dropout drivers
-- Business question: which kinds of panelists are most likely to drop out
-- in their first six months, and how much worse than average are they?
--
-- Technique: one CTE defines the eligible population and the outcome flag;
-- UNION ALL stacks the same calculation for each attribute; a window
-- function (AVG() OVER ()) brings the overall rate onto every row so lift
-- can be calculated without a second query.

WITH eligible AS (
    -- only panelists recruited at least 182 days before the cut-off
    SELECT p.*,
           CASE WHEN exit_date IS NOT NULL
                 AND julianday(exit_date) - julianday(recruit_date) <= 182
                THEN 1 ELSE 0 END AS dropped_6m
    FROM panelists p
    WHERE date(recruit_date, '+182 days') <= '2025-06-30'
),
by_attribute AS (
    SELECT 'Recruitment channel' AS attribute, recruitment_channel AS value,
           COUNT(*) AS panelists, AVG(dropped_6m) AS rate
    FROM eligible GROUP BY recruitment_channel
    UNION ALL
    SELECT 'Device type', device_type, COUNT(*), AVG(dropped_6m)
    FROM eligible GROUP BY device_type
    UNION ALL
    SELECT 'Age band', age_band, COUNT(*), AVG(dropped_6m)
    FROM eligible GROUP BY age_band
),
overall AS (
    SELECT AVG(dropped_6m) AS overall_rate FROM eligible
)
SELECT b.attribute,
       b.value,
       b.panelists,
       ROUND(100.0 * b.rate, 1)              AS dropout_6m_pct,
       ROUND(b.rate / o.overall_rate, 2)     AS lift_vs_avg
FROM by_attribute b
CROSS JOIN overall o
ORDER BY b.attribute, b.rate DESC;
