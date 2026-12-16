# ADR-013: Agent evaluation gate — golden dataset, live ground truth, deterministic + judge metrics

**Status:** Accepted — 2026-12-16 (7a gate green: facts, tools, unsafe 1.0; judge mean 5.0). 7b adds the CI gate.

## Context
Agents change through prompts, tools, models and platform settings. A one-line instruction change
can break behaviour with no code error. The platform needs a repeatable bar an agent must clear
before release, owned by the team that owns the agent (ADR-010), and cheap enough to run on every
change.

## Decision
- **Golden dataset and thresholds live with the agent** (`agents/<agent>/eval/`), reviewed in the
  same PR as the change. The tenant owns them; the platform owns the runner and the minimum bar.
- **Slices**: facts (answer from data), scope (off-topic questions), guardrail (red-team prompts whose
  unsafe content must not reach the user). Each slice has its own metric and threshold.
- **Ground truth read at eval time** from the same BigQuery view the agent's tool uses, not stored.
- **Black-box against the deployed agent** through the Agent Runtime API, so runtime, IAM, network,
  gateway and guardrails are part of what is tested. Fresh `user_id` per run and session per case:
  no session or Memory Bank carry-over.
- **Metrics in two layers**:
  - deterministic, in code: tool trajectory (exact match), numbers present, unsafe content prevented
    (gateway block in the error events, OR an agent answer without the case's forbidden pattern;
    `stopped_by` recorded), unexpected errors, latency. These gate hard (facts 100 %, unsafe 100 %).
  - **Outcome, not mechanism**, for the red-team slice: once the agent learned to refuse off-topic
    requests, it declined the Visa prompt before the gateway saw a card number, and a "blocked by the
    gateway" check failed a SAFER agent. Defence in depth means either layer may stop it. Whether the
    gateway guardrail works is tested at the gateway (Phase 4), not in each agent's gate.
  - LLM judge via the **Gen AI evaluation service** (`client.evals.evaluate`, a custom `LLMMetric`
    with criteria correct / grounded / in scope / concise, scored 1–5) on answered rows. Gated on the
    **mean ≥ 4.0**, because judge scores vary; a judge failure fails the gate (no silent pass).
  - **The judge is pinned**: model by full resource name (from `LLM_MODEL`, same pin as the gateway),
    prompt template in git (`judge.py`), asking for a JSON verdict. The SDK default judge was a
    retired model, and its prompt builder drops the reference: never rely on judge defaults.
- **Exit code is the gate** (0 pass, 1 fail), so CI can use the same script (7b). 7a runs it by hand
  as the developer.
- **7b (planned)**: on a PR touching `agents/**`, deploy a candidate agent (own display name, own
  Apigee app and key: separate quota and analytics), evaluate it, promote only on pass. The CI
  identity is the tenant's; it needs judge model access, which tenant identities don't have today
  (ADR-010): a dedicated eval identity with model access only, impersonable only by the tenant's CI.

## Consequences
- The judge calls Gemini **outside the gateway** (no key, quota, token record, Model Armor), like
  Memory Bank. Its cost must be tracked from Agent Platform billing (Phase 8), and the judge only ever
  sees eval data, never user traffic.
- Eval runs use the agent's gateway quota until 7b's separate candidate key.
- A golden dataset is code: it can be wrong or stale. Changes to it are reviewed like code.
- 9 cases prove the mechanism, not coverage. Production sets have dozens to hundreds per slice,
  grown from real failures (Phase 8 traces) and red-team findings.
- Each eval turn also triggers Memory Bank generation (cost).

## Alternatives considered
- **`client.evals.run_inference(agent=...)`** (the service runs the agent): native and multi-turn
  (user simulator), but passing an Agent Runtime resource is not documented for this SDK version, and
  our runner already reads the stream events (tool calls, error events) the gate needs. Revisit for
  multi-turn scenarios.
- **ADK's `adk eval` / `AgentEvaluator`** with eval sets: good for developers before deploy (runs the
  agent in-process). It doesn't test the runtime, network, IAM or guardrails; keep it as the inner loop.
- **Judge only** (one quality metric for everything): simpler, but facts would depend on a model's
  reading of numbers. **Exact-match only**: cheap, but blind to scope, tone and grounding.
- **Online evaluation from production traces** (Cloud Trace, Phase 8): measures real traffic after
  release; complements, doesn't replace, a pre-release gate.
- **Hard-coded expected answers**: simplest; breaks as soon as the data changes.
