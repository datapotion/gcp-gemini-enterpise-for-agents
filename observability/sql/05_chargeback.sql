-- SERVICE : BigQuery over the gateway usage log, plus one number from the billing export
-- LAYER   : Cost — chargeback, step 2 of 2: split the shared model bill per team (8b)
-- WHY     : The bill says "the platform project spent X on Gemini" (05a: @platform_cost). The
--           gateway log says "app A used 70% of the tokens". Together: app A owes 70% of X. A token
--           share is a fair proxy when one model serves everyone; with several models, split per
--           model (or use prices).
-- Run:      bash scripts/cost-report.sh chargeback
WITH tokens_per_app AS (
  SELECT jsonPayload.app AS app, SUM(CAST(jsonPayload.tokens_total AS INT64)) AS tokens
  FROM `@@PLATFORM@@.llm_usage.llm_gateway_usage`
  WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
  GROUP BY app
)
SELECT
  app,
  tokens,
  ROUND(100 * SAFE_DIVIDE(tokens, SUM(tokens) OVER ()), 1)            AS token_share_pct,
  ROUND(@platform_cost * SAFE_DIVIDE(tokens, SUM(tokens) OVER ()), 4) AS charged_cost,
  @billing_currency                                                   AS billing_currency
FROM tokens_per_app
ORDER BY tokens DESC
