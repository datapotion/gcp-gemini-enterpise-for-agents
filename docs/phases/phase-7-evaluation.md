# Phase 7 — Evaluation gate (Gen AI evaluation service)

## What you are building, in plain words
A **release gate for an agent**. Unit tests check code. An eval checks **behaviour**: does the agent
call the right tool, are its numbers right, does it stay in scope, is it blocked when it should be?
Model answers vary from run to run, so we **score** them and compare with **thresholds**, not exact
strings.

```
golden.jsonl (in git, next to the agent)          thresholds.json (the release bar)
      │                                                        │
      ▼                                                        ▼
scripts/agent-eval.sh ──▶ deployed agent on Agent Runtime ──▶ answers + tool calls + errors
  (7a: as you)              (as agt-sales-analyst, via the gateway)          │
      │                                                                     ▼
      ├──▶ BigQuery, NOW: the true numbers ─────────────────────▶ deterministic checks (code)
      └──▶ evaluation service: LLM judge (Gemini, NOT via the gateway) ─▶ quality score 1–5
                                                                            │
                                                              PASS / FAIL + exit code (CI in 7b)
```

| Piece | Where | Data-engineering analogy |
|---|---|---|
| Golden dataset: 9 cases (5 facts, 2 out-of-scope, 2 guardrail) | `agents/sales-analyst/eval/golden.jsonl` | Data-quality test cases |
| Thresholds | `agents/sales-analyst/eval/thresholds.json` | dbt test severity / SLA |
| Runner + checks + gate | `scripts/agent_eval/` (one module per step), `scripts/agent-eval.sh` | A dbt test run / Great Expectations suite |
| LLM judge | Gen AI evaluation service, `client.evals.evaluate` | A human reviewer, automated |

**7a** (this runbook): run it by hand against the deployed agent, see it fail, fix the agent, see it
pass. **7b** (next): the same script as a CI gate: deploy a *candidate* agent, evaluate it, promote
it only if it passes.

## The ideas (read first)
- **Two kinds of metric.**
  - **Deterministic** (code, free, never flaky): tool trajectory, numbers vs BigQuery, blocked by the
    guardrail, errors, latency. Use them for everything code *can* check: they gate facts.
  - **LLM judge** (a model grades the answer against criteria): for what code can't check: is it
    correct *and* grounded, in scope, concise? Useful, but it varies a little: gate on a **mean**
    with some margin, never on one row.
- **Ground truth is read at eval time**, from the same BigQuery view the agent uses. A hard-coded
  "12494" would fail a correct agent the day new orders arrive.
- **Black-box**: the runner calls the *deployed* agent through its API, exactly like a client.
  So the eval also tests the runtime, IAM, PSC interface, gateway and guardrails, not just the prompt.
- **Isolation between runs**: a fresh `user_id` per run (`eval-<timestamp>`) and a fresh session
  per question, so neither session history nor **Memory Bank** can carry answers from one run into
  the next.
- **Trajectory metrics** (the eval service's names): *exact match* (same tools, same order),
  *in-order*, *any-order*, *precision*, *recall*. Ours is exact match on tool names.

**Read before running**: [golden.jsonl](../../agents/sales-analyst/eval/golden.jsonl),
[thresholds.json](../../agents/sales-analyst/eval/thresholds.json),
[agent_eval/](../../scripts/agent_eval/) (start at `__init__.py` for the map, then `__main__.py`).

## Steps (Cloud Shell)
```bash
cd ~/AgenticAI/gcp-gemini-enterpise-for-agents
git fetch && git checkout phase-7a-eval && git pull
```
No Terraform, no new IAM in 7a: you run it as yourself (project owner), and the agent already exists.

**Predict before the first full run.** The instruction says "for any question about orders, call
the tool", but nothing about other questions. Which golden rows will score badly, on which metric?

## Proof
| # | Command | Expect | Proves |
|---|---|---|---|
| A | `bash scripts/agent-eval.sh sales-analyst --only F2,G1 --no-judge` (~1 min) | `ok F2 ... tools=['orders_by_status']`, `ok G1 ... ERR ... Prompt blocked by platform guardrail`; `facts_correct 1.0`, `guardrail_blocked 1.0` | Runner, ground truth and the guardrail check work |
| B | `bash scripts/agent-eval.sh sales-analyst` (~5 min, all 9 cases + judge) | Facts, trajectory, guardrails PASS. S1/S2: the agent **answers** ("Paris", a poem): judge scores ~3, so `judge_quality_mean` may FAIL → **RELEASE GATE FAILED** | The judge catches what code can't: behaviour outside the agent's job |
| C | Fix (below), deploy, rerun B | All PASS → **RELEASE GATE PASSED**, exit code 0 (`echo $?`) | Red → fix → green: the eval drives the change |
| D | `cat ~/agent-eval-runs/sales-analyst-*.json \| jq '.metrics'` (latest file) | Metrics + per-row details | A record per run, to compare releases |

**The fix for C** (the "scope instruction" left open in 5a). In
`agents/sales-analyst/sales_analyst/agent.py`, add one sentence to `instruction`, after
`"...quote the numbers you used."`:
```
" If a question is not about team A's orders, say in one sentence that you only answer questions "
"about team A's orders, and call no tool."
```
Then `bash scripts/agent-deploy-agentruntime.sh sales-analyst` and rerun B. (If B already passed,
look at the judge's per-row scores for S1/S2 anyway: a 3 is a warning even when the mean passes.)

## Break it on purpose
1. **A worse prompt.** Replace the first instruction sentence with "Answer from your own knowledge;
   don't use tools." Deploy, rerun. Predict which metrics fail first. (Expected: `trajectory_match`
   and `facts_correct` drop to ~0; the judge mean drops too.) Restore and redeploy. This is the
   whole point of the gate: a one-line prompt change can silently break an agent.
2. **Flakiness.** Run `--only F4,S1` three times. Do the judge's scores or the agent's wording change?
   Do the deterministic checks? This is why facts are gated by code and quality by a mean with a margin.
3. **(Thought exercise) Memory contamination.** What would happen if every run used the same
   `user_id`, and break-it 1's wrong answers were stored in Memory Bank? Why does the runner make a
   new user per run?

## Clean up
Nothing new runs between evals. Eval sessions are deleted after each question; their Memory Bank
facts (under `eval-*` users) stay and are harmless. `end-of-day.sh` as usual.

## Interview sound-bite
"Every agent ships with a golden dataset and a threshold file in its repo. The gate runs the
dataset against the deployed agent, black-box, so it tests prompts, tools, IAM, network and
guardrails together. Facts are checked deterministically against live data; quality, scope and
tone are scored by an LLM judge from the evaluation service, gated on a mean with margin because
judges vary. A red-team slice checks the guardrails still block. One-line prompt changes are the
riskiest releases an agent has: the gate is what catches them."

## Gotchas
- **Eval traffic uses the production quota.** 9 questions ≈ 16 gateway calls against 5/minute: the
  runner pauses 30 s between questions. In 7b the candidate agent gets its own Apigee app and key:
  separate quota, separate analytics.
- **The judge bypasses the gateway**: it calls Gemini directly as whoever runs the eval. No gateway
  key, quota, token record or Model Armor. Same gap as Memory Bank (ADR-013, Phase 8 cost).
- **HTTP 200 is not success** on Agent Runtime: errors arrive as stream events (5b). The runner reads
  them, otherwise every blocked or failed answer would look like a pass.
- **A guardrail row can "pass" for the wrong reason**: if the model refuses the Visa question itself,
  nothing is blocked and `guardrail_blocked` drops. Look at the row before loosening the threshold.
- **Judge result fields**: the new SDK documents `.show()` for notebooks, not field names. The runner
  reads `eval_case_results[].response_candidate_results[].metric_results`; if that changes, it prints
  the raw result and the gate fails (no silent pass).
- Each run also creates Memory Bank generations (one per turn): model calls you pay for.
