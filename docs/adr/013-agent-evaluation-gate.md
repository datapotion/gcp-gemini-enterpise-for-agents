# ADR-013: Agent evaluation gate — golden dataset, live ground truth, deterministic + judge metrics

**Status:** Accepted for 7a — 2026-12-16 (gate green: facts, tools, unsafe 1.0; judge mean 5.0). Accepted for 7b — 2026-12-17 (PR check green on a harmless change; a tool-less prompt failed on trajectory 0.44, facts 0.2, judge 2.57 and never reached prod; release after merge + approval deployed prod).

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
- **7b, the gate in CI** (accepted 2026-12-17; runbook 7b):
  - **PR** touching the agent: Cloud Build deploys `<agent>-candidate` (own identity
    `agt-<agent>-candidate`, own Apigee app and key: own quota and analytics line), then runs the
    gate against it. The build's exit code is the PR check.
  - **Merge**: after a human approval, the same pipeline identity deploys the prod agent.
  - **Three identities, one job each.** The build runs as a CI identity in the CI project
    (`sa-ci-<tenant>`), which may only BORROW two tenant identities: the **deploy identity**
    (`sa-deploy-<tenant>`, changes agents, no model access) for the deploy steps, and the **eval
    identity** (`sa-eval-<tenant>`: `aiplatform.user` for the judge and agent calls, read-only
    BigQuery) for the eval step. The deployer can't borrow the eval identity.
  - First attempt, rejected by the platform: the triggers ran AS `sa-deploy-team-a` (another
    project). Cloud Build allows a cross-project build identity only inside an organisation
    (`iam.disableCrossProjectServiceAccountUsage` off); without one (ADR-001) trigger creation fails.
    A same-project runner that impersonates works anywhere and is the usual production shape.
  - POC layout: CI identity and triggers in the platform project (the only GitHub connection).
    Production: the tenant's own CI project, using a platform template.
- **Ownership** (the platform/tenant line of ADR-010, applied to release):

  | Platform owns | Tenant owns |
  |---|---|
  | Identities and IAM (`sa-deploy-*`, `sa-eval-*`, `agt-*`) | The agent: code, prompt, tools |
  | The pipeline template (candidate -> eval -> release) | The golden dataset, incl. its own red-team cases |
  | The eval runner and judge setup (pinned model, template plumbing) | Thresholds STRICTER than the floor |
  | The safety floor: generic red-team cases, `unsafe_prevented` = 1.0, no release without a pass | Running its pipeline; approving its releases |
  | The rails: gateway keys (incl. candidates), network, quotas | |

  Why not all-tenant: every team would relearn the 7a pitfalls (judge defaults, HTTP 200 hiding
  errors) and could lower the safety floor under deadline pressure. Why not all-platform: a release
  bottleneck, and only the team knows what a correct answer is. A legitimate alternative for an
  organisation with few agents: teams own eval fully, the platform only identities and rails.

## Consequences
- The judge calls Gemini **outside the gateway** (no key, quota, token record, Model Armor), like
  Memory Bank. Its cost must be tracked from Agent Platform billing (Phase 8), and the judge only ever
  sees eval data, never user traffic.
- Eval runs by hand (7a) use the prod agent's gateway quota; in CI (7b) the candidate has its own.
- **7b honest limits**: (1) the CI identity can borrow both the deployer and the eval identity, so the
  split gives audit clarity and stops accidents but is not a hard wall (that needs an eval the
  tenant can't run as);
  (2) `aiplatform.user` is broader than a run needs: narrow to a custom role from a run's permission
  errors; (3) nothing proves the released commit passed: needs required PR checks (branch
  protection) and, in production, an attestation checked by the release step. Branch protection is on, but a repo admin can still bypass it (not closed in the POC); a required check whose trigger is path-filtered also blocks PRs that never run it;
  (4) one candidate slot per agent: concurrent PRs overwrite each other (production: a candidate per PR);
  (5) `latency_max_s` on the single slowest call gave a false red (gateway hang): gate on a percentile.
- **Our runner is not yet generic**: `judge.py` (criteria) and `ground_truth.py` (orders_by_status)
  are sales-analyst specific, so today they are tenant code. To become the platform's runner, criteria
  move to a config file and truth to a SQL query per case, both in `agents/<agent>/eval/`.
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
