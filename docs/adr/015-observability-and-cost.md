# ADR-015: Observability and cost — agent traces, the gateway as the meter, billing export for the bill

**Status:** Accepted for tracing and metering — 2026-12-23 (runbook 8, proofs A–E and I). The
billing-export reports (proofs F–H: services, spend outside the gateway, chargeback) are built but not
yet checked against real billing data, and the token-burn alert has not been seen firing.

## Context
Clients ask three things once agents run: "why was it slow or wrong?", "is it healthy?" and "what
does it cost, and who pays?". Model spend is per token, shared across teams, and partly invisible:
the eval judge (ADR-013) and Memory Bank call models outside the gateway (ADR-007). The gateway also
skipped token counting when the response guardrail blocked an answer, although the model was paid.

## Decision
- **Traces from the runtime.** Agent Runtime's OpenTelemetry export is on for every agent
  (`GOOGLE_CLOUD_AGENT_ENGINE_ENABLE_TELEMETRY`), into the agent's own project. Prompts and
  answers are **not** captured: trace readers would see users' questions.
- **The gateway is the meter.** One JSON usage line per request (Apigee MessageLogging in the
  PostClientFlow, so errors are logged too): app, model, status, guardrail verdicts, tokens, model
  latency. Usage is read **before** the response guardrail, so blocked answers are counted.
- **One log, two consumers.** A log sink to BigQuery (`llm_usage`, partitioned) for questions about
  the past; log-based metrics for the dashboard and alerts.
- **The bill as data.** Cloud Billing export to BigQuery (`billing_export`, multi-region for the
  backfill), enabled by a human (it has no API). Reports as SQL in git (`observability/sql`).
- **Chargeback = platform model cost × token share per app.** Model cost billed to a tenant project
  = spend outside the gateway, reported, not hidden. Two queries, not a join: the export is in `US`, the
  usage log in our region, and BigQuery can't join across locations. One total travels, not the tables.
- **Two alerts, each with an action**: gateway 5xx (fix the backend), token burn per app (rotate the
  key). Notification channels are set by hand: they hold personal addresses.
- **Budgets per tenant, alerts only.** No automatic billing cut-off.

## Consequences
- Platform and tenant data live in different projects: traces in team-a, the usage log and
  dashboard in platform. A metrics scope joins the agents' metrics into the platform dashboard, if
  allowed without an organisation (runbook step 6).
- Token share is a fair split for one model; with several models at different prices, split per
  model or price the tokens.
- The usage log is metadata only (no prompts), so it can be kept 13 months and read widely.
- Spend outside the gateway is visible but not prevented: preventing it means no model IAM in tenant
  projects, which the judge and Memory Bank currently need.
- Logging every request costs money at real volume beyond the free allotment: production samples or
  keeps the line lean.

## Alternatives considered
- **Apigee Analytics** for tokens: built in, per app and product, but custom fields (tokens) need
  analytics custom dimensions, the data stays inside Apigee, and it can't be joined with the bill.
- **Apigee's LLM token policies** (LLMTokenQuota, token analytics): counting and capping tokens
  natively; not verified on our eval org type (ADR-007). Worth revisiting for token quotas.
- **Tokens from traces** (`gen_ai.usage.*` span attributes): per agent, but only for agents that
  emit traces, and traces are sampled. The gateway sees every call.
- **Labels on Agent Runtime + the billing export** for per-agent cost: covers runtime compute, not
  the shared model bill (billed to the platform project).
- **A hard budget cap** (disable billing): stops spend, also stops and may delete everything.
  Sandbox only.
