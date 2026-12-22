-- SERVICE : BigQuery over the gateway usage log
-- LAYER   : Cost + safety — tokens paid for answers the user never saw (8b)
-- WHY     : When the RESPONSE guardrail blocks an answer, the model has already done the work:
--           the tokens are billed. Until Phase 8 the gateway didn't record them (the usage step
--           ran after the block). A high number here = an agent that keeps provoking unsafe output.
-- Run:      bash scripts/cost-report.sh blocked
SELECT
  jsonPayload.app                              AS app,
  COUNT(*)                                     AS blocked_responses,
  SUM(CAST(jsonPayload.tokens_total AS INT64)) AS tokens_billed_not_delivered
FROM `@@PLATFORM@@.llm_usage.llm_gateway_usage`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
  AND jsonPayload.response_verdict = 'MATCH_FOUND'
GROUP BY app
ORDER BY tokens_billed_not_delivered DESC
