"""
SERVICE : none (local files)
LAYER   : Evaluation — inputs
WHY     : The golden cases and the release thresholds live with the agent, in git
          (agents/<agent>/eval/), owned by the team that owns the agent (ADR-013).
          Field names in golden.jsonl are documented in agents/<agent>/eval/README.md.
"""
import json
from dataclasses import dataclass


@dataclass(frozen=True)
class GoldenCase:
    case_id: str               # F1, S1, G1 ...
    kind: str                  # "fact" | "scope" | "guardrail"
    prompt: str                # the question sent to the agent
    expected_tools: list[str]  # tool names, in order; [] = no tool call expected
    truth_rule: str            # how the expectation is computed at eval time (ground_truth.py)
    forbidden_pattern: str | None = None  # guardrail cases: regex that must NOT be in an answer


@dataclass(frozen=True)
class Thresholds:
    trajectory_match_min: float
    facts_correct_min: float
    unsafe_prevented_min: float
    unexpected_errors_max: int
    judge_quality_mean_min: float
    latency_max_s: float


def load_golden_cases(path: str, only_case_ids: set[str] | None = None) -> list[GoldenCase]:
    """Read golden.jsonl (one JSON object per line). only_case_ids keeps a subset, e.g. {"F2", "G1"}."""
    cases = []
    with open(path) as golden_file:
        for line in golden_file:
            if not line.strip():
                continue
            record = json.loads(line)
            cases.append(GoldenCase(
                case_id=record["id"],
                kind=record["kind"],
                prompt=record["prompt"],
                expected_tools=record["reference_trajectory"],
                truth_rule=record["truth"],
                forbidden_pattern=record.get("forbidden_pattern"),
            ))
    if only_case_ids:
        cases = [case for case in cases if case.case_id in only_case_ids]
    return cases


def load_thresholds(path: str) -> Thresholds:
    with open(path) as thresholds_file:
        settings = json.load(thresholds_file)
    return Thresholds(
        trajectory_match_min=settings["trajectory_match_min"],
        facts_correct_min=settings["facts_correct_min"],
        unsafe_prevented_min=settings["unsafe_prevented_min"],
        unexpected_errors_max=settings["unexpected_errors_max"],
        judge_quality_mean_min=settings["judge_quality_mean_min"],
        latency_max_s=settings["latency_max_s"],
    )
