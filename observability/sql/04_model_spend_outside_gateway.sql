-- SERVICE : BigQuery over the Cloud Billing export
-- LAYER   : Cost governance — model spend the gateway never saw (8b)
-- WHY     : Gateway calls are billed to the PLATFORM project (sa-apigee-runtime calls the model).
--           So any model SKU billed to a TENANT project bypassed the gateway: no key, no quota, no
--           token record, no Model Armor. Expected here: the eval judge (7a) and Memory Bank (5b).
--           Anything else is a direct model call someone should explain.
-- Run:      bash scripts/cost-report.sh outside
SELECT
  project.id                     AS project_id,
  service.description            AS service_name,
  sku.description                AS sku_name,
  ROUND(SUM(cost), 4)            AS total_cost,
  ANY_VALUE(currency)            AS billing_currency
FROM `@@PLATFORM@@.billing_export.gcp_billing_export_v1_*`
WHERE usage_start_time >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
  AND project.id != '@@PLATFORM@@'
  AND (LOWER(sku.description) LIKE '%gemini%'
       OR LOWER(sku.description) LIKE '%token%'
       OR LOWER(service.description) LIKE '%agent platform%'
       OR LOWER(service.description) LIKE '%vertex%')
GROUP BY project_id, service_name, sku_name
HAVING total_cost > 0
ORDER BY total_cost DESC
