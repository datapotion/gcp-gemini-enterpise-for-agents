"""
SERVICE : Agent Runtime REST API (the agent under test) + BigQuery REST API (ground truth)
          + Gen AI evaluation service (`client.evals`, the LLM judge)
LAYER   : Evaluation (Phase 7a). Started by scripts/agent-eval.sh (`python -m agent_eval`).
WHY     : A release gate for an agent. Unit tests check code; this checks BEHAVIOUR, scored
          against thresholds, because model answers vary from run to run.

          Modules, in the order a run uses them:
            golden_dataset.py  load the golden cases and the thresholds (agents/<agent>/eval/)
            agent_client.py    RUN: send each question to the DEPLOYED agent, as a client would
                               (fresh session per question, fresh user per run: no session or
                               Memory Bank carry-over between runs)
            ground_truth.py    TRUTH: read the true numbers from BigQuery NOW, from the same view
                               the agent uses, and turn them into each case's expectation
            checks.py          SCORE (code): tools called, numbers, guardrail blocks, errors, latency
            judge.py           SCORE (model): LLM judge from the evaluation service for what code
                               can't check (correct, grounded, in scope, concise?)
            gate.py            GATE: compare the metrics with the thresholds -> pass / fail
            report.py          console lines + a JSON record of the run
            __main__.py        the command line: wires the steps together, exit code 0 / 1

          The judge calls Gemini DIRECTLY, as the identity running this script: not through the
          gateway (no key, quota or Model Armor). Same governance gap as Memory Bank (ADR-013).
"""
