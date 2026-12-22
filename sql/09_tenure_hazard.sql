-- 09 · When in a panelist's life does dropout happen?
-- Business question: how does the risk of leaving change with tenure?
--
-- Technique: survival-style "hazard" table. For each 4-week tenure block,
-- count panelists at risk at the start of the block and how many exit
-- during it. Panelists still enrolled are only counted for blocks they
-- were fully observed in (right-censoring).

WITH life AS (
    SELECT p.panelist_id,
           p.exit_date IS NOT NULL                         AS exited,
           MAX(r.week_number)                              AS last_week_seen,
           CASE WHEN p.exit_date IS NOT NULL
                THEN COALESCE(MAX(r.week_number), 0) + 1 END AS exit_week
    FROM panelists p
    LEFT JOIN weekly_reports r USING (panelist_id)
    GROUP BY p.panelist_id
),
blocks(block) AS (
    SELECT 1 UNION ALL SELECT block + 1 FROM blocks WHERE block < 13   -- recursive CTE: blocks 1-13
),
grid AS (
    SELECT b.block,
           (b.block - 1) * 4 + 1 AS first_week,
           b.block * 4           AS last_week,
           l.*
    FROM blocks b CROSS JOIN life l
)
SELECT block                                                    AS tenure_block,
       'weeks ' || first_week || '-' || last_week               AS weeks,
       SUM(CASE WHEN (exited AND exit_week >= first_week)
                  OR (NOT exited AND last_week_seen >= last_week) THEN 1 ELSE 0 END) AS at_risk,
       SUM(CASE WHEN exited AND exit_week BETWEEN first_week AND last_week THEN 1 ELSE 0 END) AS exits,
       ROUND(100.0 *
             SUM(CASE WHEN exited AND exit_week BETWEEN first_week AND last_week THEN 1 ELSE 0 END) /
             SUM(CASE WHEN (exited AND exit_week >= first_week)
                        OR (NOT exited AND last_week_seen >= last_week) THEN 1 ELSE 0 END), 2) AS hazard_pct
FROM grid
GROUP BY block
ORDER BY block;
