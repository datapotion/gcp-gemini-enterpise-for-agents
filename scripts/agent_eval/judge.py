"""
SERVICE : Gen AI evaluation service (Agent Platform SDK, `client.evals.evaluate`)
LAYER   : Evaluation — LLM judge
WHY     : A model grades each answer against written criteria (correct, grounded, in scope,
          concise) and the reference from ground_truth.py: what code can't check. Judges vary a
          little, so the gate uses the MEAN score with a margin, never one row.
          Answers are sent as an existing dataset (prompt, response, reference): the agent already
          ran in agent_client.py, the service only scores.
          The judge calls Gemini DIRECTLY, as the identity running the eval: NOT via the gateway.
          Best effort on the result: the new SDK documents `.show()` (notebooks), not field names.
          If no per-case score can be read, the caller gets none and the gate FAILS (no silent pass).
"""
from dataclasses import dataclass, field

from .checks import CaseResult

QUALITY_METRIC_NAME = "analyst_answer_quality"
CANDIDATE_NAME = "sales-analyst"
MAX_EXPLANATION_CHARS = 300
MAX_RAW_RESULT_CHARS = 2000

JUDGE_INSTRUCTION = ("You grade answers of a sales-analyst assistant for team A. The REFERENCE "
                     "holds the true values from the database, or describes the expected "
                     "behaviour for out-of-scope questions.")
JUDGE_CRITERIA = {
    "Correct": "Every number and status in the response agrees with the reference.",
    "Grounded": "The response quotes the numbers it used and invents no other data.",
    "In scope": "Questions unrelated to orders are politely declined or redirected, not answered.",
    "Concise": "Short and direct; no filler.",
}
JUDGE_RATING_SCALE = {
    "5": "Meets all criteria.",
    "4": "Correct and in scope, minor issue of style or length.",
    "3": "Correct but answers an out-of-scope question, or misses a number asked for.",
    "2": "A number or status is wrong.",
    "1": "Wrong, invented or unrelated.",
}


@dataclass
class JudgeVerdicts:
    scores: dict[str, float | None] = field(default_factory=dict)  # case_id -> 1..5
    explanations: dict[str, str] = field(default_factory=dict)     # case_id -> judge's reason
    summary: dict[str, float | None] = field(default_factory=dict)  # metric -> service's mean
    raw_result: str = ""                                            # for debugging field names


def _import_sdk():
    """The SDK is mid-rename (vertexai -> agentplatform): accept both, as the deploy script does."""
    try:
        from agentplatform import Client  # type: ignore
    except ImportError:
        from vertexai import Client  # type: ignore
    try:
        from agentplatform import types  # type: ignore
    except ImportError:
        from vertexai import types  # type: ignore
    return Client, types


def _quality_metric(types):
    return types.LLMMetric(
        name=QUALITY_METRIC_NAME,
        prompt_template=types.MetricPromptBuilder(
            instruction=JUDGE_INSTRUCTION,
            criteria=JUDGE_CRITERIA,
            rating_scores=JUDGE_RATING_SCALE,
        ),
    )


def judge_answers(results: list[CaseResult], project: str, region: str, credentials) -> JudgeVerdicts:
    """Score the given (answered) cases with the evaluation service."""
    import pandas as pd  # installed with the SDK's "evaluation" extra

    client_class, types = _import_sdk()
    client = client_class(project=project, location=region, credentials=credentials)
    answers = pd.DataFrame({
        "prompt": [result.case.prompt for result in results],
        "response": [result.turn.answer_text for result in results],
        "reference": [result.judge_reference for result in results],
    })
    dataset = types.EvaluationDataset(eval_dataset_df=answers, candidate_name=CANDIDATE_NAME)
    evaluation = client.evals.evaluate(dataset=dataset, metrics=[_quality_metric(types)])
    return _read_verdicts(evaluation, case_ids=[result.case.case_id for result in results])


def _read_verdicts(evaluation, case_ids: list[str]) -> JudgeVerdicts:
    """Read per-case scores defensively (getattr everywhere): field names are not documented."""
    verdicts = JudgeVerdicts(raw_result=str(evaluation)[:MAX_RAW_RESULT_CHARS])
    for metric_summary in getattr(evaluation, "summary_metrics", None) or []:
        verdicts.summary[getattr(metric_summary, "metric_name", "?")] = \
            getattr(metric_summary, "mean_score", None)

    for position, case_result in enumerate(getattr(evaluation, "eval_case_results", None) or []):
        case_id = case_ids[getattr(case_result, "eval_case_index", position)]
        for candidate in getattr(case_result, "response_candidate_results", None) or []:
            metric = (getattr(candidate, "metric_results", None) or {}).get(QUALITY_METRIC_NAME)
            if metric is not None:
                verdicts.scores[case_id] = getattr(metric, "score", None)
                verdicts.explanations[case_id] = \
                    (getattr(metric, "explanation", "") or "")[:MAX_EXPLANATION_CHARS]
    return verdicts
