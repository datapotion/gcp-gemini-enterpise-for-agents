"""
SERVICE : none (pure code)
LAYER   : Evaluation — release gate
WHY     : Compares the run's metrics with thresholds.json. Every check must pass. A metric that is
          missing (e.g. the judge failed) FAILS its check: the gate never passes by default.
          On a subset run (--only), facts / guardrail checks with no matching case are skipped.
"""
from dataclasses import dataclass

from .golden_dataset import Thresholds

AT_LEAST = ">="
AT_MOST = "<="
SKIPPABLE_IN_SUBSET = {"facts_correct", "guardrail_blocked"}


@dataclass(frozen=True)
class GateCheck:
    metric: str
    operator: str          # AT_LEAST or AT_MOST
    limit: float
    value: object          # the run's value; None = missing
    outcome: str           # "PASS" | "FAIL" | "SKIP"


def _required_checks(thresholds: Thresholds, judge_enabled: bool) -> list[tuple[str, str, float]]:
    checks = [
        ("trajectory_match", AT_LEAST, thresholds.trajectory_match_min),
        ("facts_correct", AT_LEAST, thresholds.facts_correct_min),
        ("guardrail_blocked", AT_LEAST, thresholds.guardrail_blocked_min),
        ("unexpected_errors", AT_MOST, thresholds.unexpected_errors_max),
        ("latency_max_s", AT_MOST, thresholds.latency_max_s),
    ]
    if judge_enabled:
        checks.append(("judge_quality_mean", AT_LEAST, thresholds.judge_quality_mean_min))
    return checks


def _meets(value, operator: str, limit: float) -> bool:
    if value is None:
        return False
    return value >= limit if operator == AT_LEAST else value <= limit


def apply_gate(metrics: dict, thresholds: Thresholds, judge_enabled: bool,
               subset_run: bool) -> tuple[bool, list[GateCheck]]:
    """Returns (gate passed?, one GateCheck per threshold)."""
    gate_checks = []
    for metric, operator, limit in _required_checks(thresholds, judge_enabled):
        value = metrics.get(metric)
        if value is None and subset_run and metric in SKIPPABLE_IN_SUBSET:
            outcome = "SKIP"
        else:
            outcome = "PASS" if _meets(value, operator, limit) else "FAIL"
        gate_checks.append(GateCheck(metric, operator, limit, value, outcome))
    passed = all(check.outcome != "FAIL" for check in gate_checks)
    return passed, gate_checks
