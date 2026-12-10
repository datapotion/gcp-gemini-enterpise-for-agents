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
- **Guardrails:** Model Armor template (PI/jailbreak, RAI, malicious URI, basic SDP) called on every
  prompt via ServiceCallout; **fail closed** (503) if Model Armor is unavailable.
- **Quota:** requests/minute from the product for now. Token-based quotas → Phase 8.
- **Proxy deployment:** script, not Terraform (separate release cycle, revisions for rollback).

## Consequences
- One audited path to the model; switching models is a product/config change, not a client change.
- Blocked prompts still consume request quota (quota runs before the guardrail) — a deliberate,
  discussable choice.
- Response-side guardrail left as a hands-on exercise; required before any production use.
- Production differences: paid Apigee org with SLA, multi-region instances, external/internal LB with
  real certificates, proxy CI (apigeelint + tests), Secret Manager for distributing keys.
