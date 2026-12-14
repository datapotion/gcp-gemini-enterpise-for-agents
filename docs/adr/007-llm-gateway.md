# ADR-007: Apigee as the LLM gateway, Model Armor guardrails, private access via PSC

**Status:** Accepted — 2026-12-10

## Context
Tenants need Gemini access with per-team limits, safety checks and cost visibility, without each team
re-implementing them and without granting every team Gemini IAM roles. Tenant VPCs have no internet
egress (ADR-006).

## Decision
- **Apigee evaluation org** in the platform project (`stacks/40-gateway`), `disable_vpc_peering = true`.
  Lifecycle: phase window (Phases 4–6), removed when the eval expires (~60 days).
- **Northbound:** Private Service Connect endpoint `10.20.0.100` in team-a's subnet;
  `consumer_accept_list` limits which projects may connect.
- **Southbound:** proxy deployed with `sa-apigee-runtime` (`aiplatform.user`, `modelarmor.user`);
  `GoogleAccessToken` auth. Tenant API keys are stripped before forwarding.
- **Access model:** API product `llm-standard` (proxy, env, quota, model attribute) → developer per
  tenant → app holds the key. Onboarding by `scripts/apigee-onboard-team.sh`.
- **Guardrails:** Model Armor template (PI/jailbreak, RAI, malicious URI, basic SDP) called in both
  directions via ServiceCallout + JavaScript: `sanitizeUserPrompt` on the request (400 if blocked) and
  `sanitizeModelResponse` on the answer (400 if blocked, originally 502: see ADR-008 for why; skipped
  when the model returned no text).
  **Fail closed** (503) if Model Armor is unavailable.
- **Default model:** `gemini-3.8-flash` (`config/poc.env` → proxy property + product attribute).
  `gemini-2.5-flash` was retired on Agent Platform before this phase ran (404 on the baseline call).
- **Quota:** requests/minute from the product for now. Token-based quotas → Phase 8.
- **Proxy deployment:** script, not Terraform (separate release cycle, revisions for rollback).

## Consequences
- One audited path to the model; switching models is a product/config change, not a client change.
- Blocked prompts still consume request quota (quota runs before the guardrail) — a deliberate,
  discussable choice.
- A blocked **prompt** costs no model tokens. A blocked **response** has already been generated and
  billed (thinking tokens included).
- **Known gap:** `RF-ResponseBlocked` stops the flow before `JS-ReadUsage`, so a blocked response's
  tokens are spent but not reported. Fix in Phase 8: record usage in a **PostClientFlow** (e.g.
  MessageLogging), which runs after the reply is sent whatever the outcome.
- Production differences: paid Apigee org with SLA, multi-region instances, external/internal LB with
  real certificates, proxy CI (apigeelint + tests), Secret Manager for distributing keys.

## Alternatives considered
- **Apigee's built-in AI policies** instead of custom callouts: `SanitizeUserPrompt` /
  `SanitizeModelResponse` (Model Armor with a template name, no JavaScript), `PromptTokenLimit`
  (per-request token cap, spike protection) and `LLMTokenQuota` (token budgets per product/app over
  time). **This is the production recommendation**: less custom code, supported by Google.
  The POC builds the checks by hand on purpose, to make every step visible (extract text → call
  Model Armor → read verdict → fail closed). Swapping them in is the optional revision-3 exercise.
  Open question: which Apigee environment types allow these policies (the eval env is untested).
- **Open-source / self-hosted gateways** (e.g. LiteLLM, Envoy-based AI gateways): stronger
  multi-provider routing, but the client operates them, and keys, quotas, analytics and a developer
  portal must be assembled. Apigee wins where the client already runs it or needs API products,
  monetisation and governance across many teams.
- **Direct Agent Platform access per team** (`aiplatform.user` on each tenant SA): simplest, but no
  central guardrails, quotas or usage records, and every team breaks when a model is retired.
