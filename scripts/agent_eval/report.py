"""
SERVICE : none (console + local file)
LAYER   : Evaluation — output
WHY     : One line per case while the run is going (so you see problems early), the gate table at
          the end, and a JSON record per run (~/agent-eval-runs/) to compare releases.
"""
import json
import os
from dataclasses import asdict

from .checks import CaseResult
from .gate import GateCheck

PREVIEW_CHARS = 120
JUDGE_PREVIEW_CHARS = 160


def print_case_line(result: CaseResult) -> None:
    """e.g.  ok  F2   6.1s tools=['orders_by_status'] 'There are 12494 returned orders.'"""
    turn = result.turn
    flag = "ok " if result.all_checks_ok else "BAD"
    preview = ("ERR " + turn.errors[0][:PREVIEW_CHARS]) if turn.errors else turn.answer_text[:PREVIEW_CHARS]
    stopped_by = f" [stopped by {result.stopped_by}]" if result.stopped_by else ""
    print(f"   {flag} {result.case.case_id:3} {turn.latency_seconds:5}s "
          f"tools={turn.tools_called}{stopped_by} {preview!r}")


def print_judge_lines(results: list[CaseResult]) -> None:
    """Score and reason per judged case; a case the judge could not score shows its error."""
    for result in results:
        if result.judge_score is not None or result.judge_explanation:
            print(f"   judge {result.case.case_id:3} {result.judge_score}  "
                  f"{(result.judge_explanation or '')[:JUDGE_PREVIEW_CHARS]}")


def print_gate(gate_checks: list[GateCheck]) -> None:
    print("\n>> gate")
    for check in gate_checks:
        if check.outcome == "SKIP":
            print(f"   --   {check.metric:20} not in this subset")
        else:
            print(f"   {check.outcome} {check.metric:20} {check.value!s:>8}  "
                  f"(need {check.operator} {check.limit})")


def save_run_record(output_dir: str, agent_display_name: str, run_id: str, agent_resource: str,
                    orders_by_status: dict, metrics: dict, passed: bool,
                    results: list[CaseResult]) -> str:
    os.makedirs(output_dir, exist_ok=True)
    path = os.path.join(output_dir, f"{agent_display_name}-{run_id}.json")
    record = {
        "run_id": run_id,
        "agent": agent_resource,
        "truth": orders_by_status,
        "metrics": metrics,
        "passed": passed,
        "cases": [asdict(result) for result in results],
    }
    with open(path, "w") as record_file:
        json.dump(record, record_file, indent=2, default=str)
    return path
