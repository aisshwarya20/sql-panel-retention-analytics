-- 01 · Data profile
-- Business question: what is in the database, and over what period?
-- Always the first query on a new dataset: row counts, date ranges and a
-- quick sanity check before any analysis.

SELECT 'panelists'          AS table_name, COUNT(*) AS row_count,
       MIN(recruit_date)    AS first_date,  MAX(recruit_date) AS last_date
FROM panelists
UNION ALL
SELECT 'weekly_reports', COUNT(*), MIN(week_start), MAX(week_start)
FROM weekly_reports
UNION ALL
SELECT 'incentive_payments', COUNT(*), MIN(payment_date), MAX(payment_date)
FROM incentive_payments
UNION ALL
SELECT 'support_contacts', COUNT(*), MIN(contact_date), MAX(contact_date)
FROM support_contacts;
