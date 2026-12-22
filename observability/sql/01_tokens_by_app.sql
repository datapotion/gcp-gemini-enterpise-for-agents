-- SERVICE : BigQuery over the gateway usage log (stacks/80-observability sink)
-- LAYER   : Cost — showback: who used how many tokens (8b)
-- WHY     : The gateway sees every model call, so its log is the per-team meter. Token fields are
--           written as strings by the proxy (always-valid JSON), so they are cast here.
-- Run:      bash scripts/cost-report.sh tokens
SELECT
  DATE(timestamp)                                   AS day,
  jsonPayload.app                                   AS app,
  jsonPayload.model                                 AS model,
  COUNT(*)                                          AS requests,
  COUNTIF(jsonPayload.prompt_verdict = 'MATCH_FOUND')   AS prompts_blocked,
  COUNTIF(jsonPayload.response_verdict = 'MATCH_FOUND') AS responses_blocked,
  SUM(CAST(jsonPayload.tokens_prompt AS INT64))     AS prompt_tokens,
  SUM(CAST(jsonPayload.tokens_completion AS INT64)) AS completion_tokens,
  SUM(CAST(jsonPayload.tokens_total AS INT64))      AS total_tokens
FROM `@@PLATFORM@@.llm_usage.llm_gateway_usage`
WHERE timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL @days DAY)
GROUP BY day, app, model
ORDER BY day DESC, total_tokens DESC
