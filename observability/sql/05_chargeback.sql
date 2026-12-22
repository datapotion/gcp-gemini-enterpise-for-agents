-- SERVICE : BigQuery: billing export JOINED with the gateway usage log
-- LAYER   : Cost — chargeback: split the platform's shared model bill per team (8b)
-- WHY     : The bill says "the platform project spent X on Gemini". The gateway log says "app A
--           used 70% of the tokens". Together: app A owes 70% of X. A token share is a fair proxy
--           when one model serves everyone; with several models, split per model (or use prices).
-- Run:      bash scripts/cost-report.sh chargeback
WITH platform_model_cost AS (
  SELECT SUM(cost) AS cost, ANY_VALUE(currency) AS currency
  FROM `@@PLATFORM@@.billing_export.gcp_billing_export_v1_*`
  WHERE usage_start_time >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
    AND project.id = '@@PLATFORM@@'
    AND (LOWER(sku.description) LIKE '%gemini%' OR LOWER(sku.description) LIKE '%token%')
),
tokens_per_app AS (
  SELECT jsonPayload.app AS app, SUM(CAST(jsonPayload.tokens_total AS INT64)) AS tokens
  FROM `@@PLATFORM@@.llm_usage.llm_gateway_usage`
  WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
  GROUP BY app
)
SELECT
  t.app,
  t.tokens,
  ROUND(100 * t.tokens / SUM(t.tokens) OVER (), 1)          AS token_share_pct,
  ROUND(c.cost * t.tokens / SUM(t.tokens) OVER (), 4)       AS charged_cost,
  c.currency
FROM tokens_per_app t CROSS JOIN platform_model_cost c
ORDER BY t.tokens DESC
