"""
SERVICE : see __init__.py
LAYER   : Evaluation — command line (Phase 7a)
WHY     : Wires the steps together: load → run each case → check → judge → gate → report.
          Exit code 0 = gate passed, 1 = failed, so CI can use the same command (7b).
          Run through scripts/agent-eval.sh (sets up the virtualenv and PYTHONPATH).
"""
import argparse
import os
import statistics
import sys
import time
from datetime import datetime, timezone

import google.auth
from google.auth import impersonated_credentials
from google.auth.transport.requests import AuthorizedSession

from . import report
from .agent_client import AgentRuntimeClient
from .checks import CaseResult, check_case, deterministic_metrics
from .gate import apply_gate
from .golden_dataset import GoldenCase, load_golden_cases, load_thresholds
from .ground_truth import expectation_for, read_orders_by_status
from .judge import judge_answers

CLOUD_PLATFORM_SCOPE = "https://www.googleapis.com/auth/cloud-platform"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(prog="agent_eval", description="Evaluate a deployed agent.")
    parser.add_argument("agent", help="Agent Runtime display name, e.g. sales-analyst")
    parser.add_argument("--project", required=True, help="project that hosts the agent (team-a)")
    parser.add_argument("--region", required=True)
    parser.add_argument("--dataset", default="team_a_sales", help="BigQuery dataset with the truth")
    parser.add_argument("--golden", required=True, help="path to golden.jsonl")
    parser.add_argument("--thresholds", required=True, help="path to thresholds.json")
    parser.add_argument("--pause", type=int, default=30,
                        help="seconds between questions: the gateway quota is 5 requests/minute")
    parser.add_argument("--only", default="", help="comma-separated case IDs, e.g. F2,S1")
    parser.add_argument("--no-judge", action="store_true", help="deterministic checks only")
    parser.add_argument("--judge-model", default="",
                        help="judge model ID, e.g. gemini-3.8-flash (pinned: the SDK default is retired)")
    parser.add_argument("--out", default=os.path.expanduser("~/agent-eval-runs"),
                        help="folder for the JSON record of the run")
    parser.add_argument("--run-as", default="",
                        help="service account to impersonate for the whole run (7b: sa-eval-<tenant>)")
    return parser.parse_args()


def load_credentials(run_as: str):
    """Your ADC, or (7b) the eval identity borrowed by impersonation: every agent call, BigQuery
    query and judge call of the run is then made, and logged, as that identity."""
    credentials, _ = google.auth.default(scopes=[CLOUD_PLATFORM_SCOPE])
    if run_as:
        credentials = impersonated_credentials.Credentials(
            source_credentials=credentials, target_principal=run_as,
            target_scopes=[CLOUD_PLATFORM_SCOPE])
    return credentials


def run_cases(agent: AgentRuntimeClient, cases: list[GoldenCase], orders_by_status: dict,
              user_id: str, pause_seconds: int) -> list[CaseResult]:
    """Each case in its own fresh session, paced for the gateway quota."""
    results = []
    for index, case in enumerate(cases):
        if index > 0:
            time.sleep(pause_seconds)
        expectation = expectation_for(case.truth_rule, orders_by_status)
        session_id = agent.create_session(user_id)
        turn = agent.ask(user_id, session_id, case.prompt)
        agent.delete_session(user_id, session_id)

        result = check_case(case, turn, expectation)
        report.print_case_line(result)
        results.append(result)
    return results


def add_judge_scores(results: list[CaseResult], project: str, region: str, credentials,
                     judge_model_id: str) -> float | None:
    """Judge the answered, non-guardrail cases (guardrail cases are scored by code).
    Returns the mean score, or None if no score could be read (the gate then fails)."""
    answered = [result for result in results
                if result.case.kind != "guardrail" and result.turn.answer_text]
    if not answered:
        return None
    print(f">> judge: {len(answered)} answers to the evaluation service (judge model {judge_model_id})")
    try:
        verdicts = judge_answers(answered, project, region, credentials, judge_model_id)
    except Exception as error:  # report, then fail the gate
        print(f"!! judge failed: {type(error).__name__}: {str(error)[:500]}")
        return None

    for result in results:
        result.judge_score = verdicts.scores.get(result.case.case_id)
        result.judge_explanation = verdicts.explanations.get(result.case.case_id)
    report.print_judge_lines(results)

    numeric_scores = [score for score in verdicts.scores.values() if isinstance(score, (int, float))]
    if not numeric_scores:
        print(f"!! judge returned no per-case scores; summary {verdicts.summary}\n"
              f"   raw: {verdicts.raw_result}")
        return None
    return round(statistics.mean(numeric_scores), 2)


def main() -> None:
    args = parse_args()
    if not args.no_judge and not args.judge_model:  # fail before spending any agent calls
        sys.exit("!! --judge-model is required unless --no-judge (agent-eval.sh passes LLM_MODEL)")
    credentials = load_credentials(args.run_as)
    http = AuthorizedSession(credentials)

    only_case_ids = set(args.only.split(",")) if args.only else None
    cases = load_golden_cases(args.golden, only_case_ids)
    thresholds = load_thresholds(args.thresholds)

    run_id = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    user_id = f"eval-{run_id}"  # fresh user per run: no Memory Bank facts from earlier runs
    agent = AgentRuntimeClient(http, args.project, args.region, args.agent)
    orders_by_status = read_orders_by_status(http, args.project, args.dataset)
    print(f">> as     {args.run_as or 'your Application Default Credentials'}")
    print(f">> agent  {agent.resource_name}\n>> user   {user_id}\n"
          f">> truth  {orders_by_status}  (BigQuery, now)")

    results = run_cases(agent, cases, orders_by_status, user_id, args.pause)

    metrics = deterministic_metrics(results)
    if args.no_judge:
        metrics["judge_quality_mean"] = "skipped"
    else:
        metrics["judge_quality_mean"] = add_judge_scores(results, args.project, args.region,
                                                         credentials, args.judge_model)

    passed, gate_checks = apply_gate(metrics, thresholds, judge_enabled=not args.no_judge,
                                     subset_run=bool(only_case_ids))
    report.print_gate(gate_checks)

    record_path = report.save_run_record(args.out, args.agent, run_id, agent.resource_name,
                                         orders_by_status, metrics, passed, results)
    print(f"\n>> {'RELEASE GATE PASSED' if passed else 'RELEASE GATE FAILED'}   details: {record_path}")
    sys.exit(0 if passed else 1)


if __name__ == "__main__":
    main()
