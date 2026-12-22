-- SERVICE : BigQuery over the Cloud Billing export (dataset billing_export)
-- LAYER   : Cost — where the money goes, by project and service (8b)
-- WHY     : The billing export is the bill itself, line by line. The wildcard keeps the billing
--           account ID out of git (table gcp_billing_export_v1_<ACCOUNT_ID>).
-- Run:      bash scripts/cost-report.sh services
SELECT
  project.id                                    AS project_id,
  service.description                           AS service_name,
  ROUND(SUM(cost), 2)                           AS total_cost,
  ROUND(SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c), 0)), 2) AS total_credits,
  ANY_VALUE(currency)                           AS billing_currency
FROM `@@PLATFORM@@.billing_export.gcp_billing_export_v1_*`
WHERE usage_start_time >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
GROUP BY project_id, service_name
HAVING total_cost > 0
ORDER BY total_cost DESC
