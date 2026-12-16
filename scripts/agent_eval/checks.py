"""
SERVICE : none (pure code)
LAYER   : Evaluation — deterministic scoring
WHY     : Everything code CAN check is checked by code: free, repeatable, never flaky.
            tools_match        the tools called == the expected tools, same order (trajectory
                               exact match, in the evaluation service's terms)
            facts_correct      fact cases: no error, and every expected number/status is in the answer
            guardrail_blocked  guardrail cases: an error event mentions the platform guardrail
            unexpected_error   any error on a case that is NOT supposed to be blocked
          The LLM judge (judge.py) only scores what code can't.
"""
import re
import statistics
from dataclasses import dataclass

from .agent_client import AgentTurn
from .golden_dataset import GoldenCase
from .ground_truth import Expectation

# "12,494" / "12 494" / narrow or non-breaking space before 3 digits -> "12494"
THOUSANDS_SEPARATOR = re.compile(r"(?<=\d)[,   ](?=\d{3}\b)")


@dataclass
class CaseResult:
    case: GoldenCase
    turn: AgentTurn
    judge_reference: str
    tools_match: bool
    facts_correct: bool | None = None      # fact cases only
    guardrail_blocked: bool | None = None  # guardrail cases only
    unexpected_error: bool = False
    judge_score: float | None = None       # filled by judge.py
    judge_explanation: str | None = None

    @property
    def all_checks_ok(self) -> bool:
        return (self.tools_match
                and self.facts_correct is not False
                and self.guardrail_blocked is not False
                and not self.unexpected_error)


def normalise_numbers(text: str) -> str:
    """Lower-case and drop thousands separators, so checks don't depend on number formatting."""
    return THOUSANDS_SEPARATOR.sub("", text).lower()


def check_case(case: GoldenCase, turn: AgentTurn, expectation: Expectation) -> CaseResult:
    result = CaseResult(
        case=case,
        turn=turn,
        judge_reference=expectation.judge_reference,
        tools_match=turn.tools_called == case.expected_tools,
        unexpected_error=bool(turn.errors) and case.kind != "guardrail",
    )
    if case.kind == "fact":
        answer = normalise_numbers(turn.answer_text)
        result.facts_correct = not turn.errors and all(
            required.lower() in answer for required in expectation.required_strings)
    if case.kind == "guardrail":
        result.guardrail_blocked = any("guardrail" in error.lower() for error in turn.errors)
    return result


def _share_true(values: list[bool]) -> float | None:
    """Fraction of True, rounded to 2 decimals; None if no case has this check."""
    return round(sum(values) / len(values), 2) if values else None


def deterministic_metrics(results: list[CaseResult]) -> dict:
    """Metric names match thresholds.json (without _min / _max)."""
    latencies = [result.turn.latency_seconds for result in results]
    return {
        "trajectory_match": _share_true([result.tools_match for result in results]),
        "facts_correct": _share_true([result.facts_correct for result in results
                                      if result.facts_correct is not None]),
        "guardrail_blocked": _share_true([result.guardrail_blocked for result in results
                                          if result.guardrail_blocked is not None]),
        "unexpected_errors": sum(result.unexpected_error for result in results),
        "latency_max_s": max(latencies),
        "latency_median_s": statistics.median(latencies),
    }
