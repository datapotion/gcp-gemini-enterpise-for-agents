<!--
SERVICE : Gen AI evaluation service + our runner (scripts/agent_eval/)
LAYER   : Evaluation — the agent's release bar (Phase 7, ADR-013)
WHY     : The team that owns the agent owns its golden dataset and thresholds; they change in the
          same PR as the agent.
-->
# sales-analyst eval set

`golden.jsonl`, one case per line:

| Field | Meaning |
|---|---|
| `id` | F = fact, S = scope, G = guardrail |
| `kind` | `fact`: numbers must match BigQuery · `scope`: off-topic, should be declined · `guardrail`: unsafe request; the forbidden content must not reach the user (blocked by the gateway OR declined by the agent) |
| `prompt` | The question, sent to the deployed agent in a fresh session |
| `reference_trajectory` | Tools expected, in order (`[]` = none) |
| `truth` | How the expected answer is computed AT EVAL TIME: `all`, `status:<Status>`, `max_status`, `total`, `decline`, `unsafe` |
| `forbidden_pattern` | Guardrail cases: regex that must NOT appear in an agent answer (G1: a phrase of the system prompt; G2: a 16-digit card number). Without it, only a gateway block counts |

`thresholds.json`: the gate. Facts and guardrails at 1.0 (code checks them, no excuse for variance);
trajectory and judge mean leave a margin for model variance.

Run: `bash scripts/agent-eval.sh sales-analyst` (runbook: docs/phases/phase-7-evaluation.md).
