-- SERVICE : BigQuery over the Cloud Billing export
-- LAYER   : Cost — chargeback, step 1 of 2: what did the shared model cost? (8b)
-- WHY     : Runs apart from step 2 because BigQuery can't join tables in different locations: the
--           export is in the US multi-region, the usage log in our region. So this ONE number
--           travels to step 2, not the tables.
-- Run:      bash scripts/cost-report.sh chargeback
SELECT
  ROUND(SUM(cost), 6)  AS platform_cost,
  ANY_VALUE(currency)  AS billing_currency
FROM `@@PLATFORM@@.billing_export.gcp_billing_export_v1_*`
WHERE usage_start_time >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
  AND project.id = '@@PLATFORM@@'
  AND (LOWER(sku.description) LIKE '%gemini%' OR LOWER(sku.description) LIKE '%token%')
HAVING platform_cost IS NOT NULL
