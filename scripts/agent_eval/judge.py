"""
SERVICE : Gen AI evaluation service (Agent Platform SDK, `client.evals.evaluate`)
LAYER   : Evaluation — LLM judge
WHY     : A model grades each answer against written criteria (correct, grounded, in scope,
          concise) and the reference from ground_truth.py: what code can't check. Judges vary a
          little, so the gate uses the MEAN score with a margin, never one row.
          Answers are sent as an existing dataset (prompt, response, reference): the agent already
          ran in agent_client.py, the service only scores.
          The judge calls Gemini DIRECTLY, as the identity running the eval: NOT via the gateway.

          What it took to make the judge work (SDK 2.12.0, found by testing, runbook 7a):
            1. OUR OWN prompt template. The SDK's MetricPromptBuilder leaves out {reference}, so
               the judge would never see the BigQuery truth.
            2. The template asks for a JSON OBJECT {"score", "explanation"}: the service parses
               the judge's reply as JSON (a bare "5" fails with "Expected a JSON object").
            3. The judge model PINNED, as a full resource name. The SDK's default judge is a
               retired model (gemini-2.5-flash); a short name like "gemini-3.8-flash" is rejected.
            4. Credentials with an email (a user login or a service account), not Cloud Shell's
               built-in metadata credentials: checked by scripts/agent-eval.sh.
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
# The service fills {prompt}, {reference}, {response} from the dataset columns of the same name.
JUDGE_OUTPUT_FORMAT = ('Reply with ONLY a JSON object, no markdown fences, exactly like:\n'
                       '{"score": <integer 1-5>, "explanation": "<one sentence>"}')


@dataclass
class JudgeVerdicts:
    scores: dict[str, float | None] = field(default_factory=dict)  # case_id -> 1..5
    explanations: dict[str, str] = field(default_factory=dict)     # case_id -> reason or error
    summary: dict[str, float | None] = field(default_factory=dict)  # metric -> service's mean
    raw_result: str = ""                                            # for debugging field names


def judge_model_resource(project: str, region: str, model_id: str) -> str:
    """The service only accepts the full resource name of the judge model."""
    return f"projects/{project}/locations/{region}/publishers/google/models/{model_id}"


def build_judge_prompt_template() -> str:
    criteria = "\n".join(f"- {name}: {meaning}" for name, meaning in JUDGE_CRITERIA.items())
    rating_scale = "\n".join(f"{score}: {meaning}" for score, meaning in JUDGE_RATING_SCALE.items())
    return (f"# Instruction\n{JUDGE_INSTRUCTION}\n\n"
            f"# Criteria\n{criteria}\n\n"
            f"# Rating Scores\n{rating_scale}\n\n"
            "## User Prompt\n<prompt>{prompt}</prompt>\n\n"
            "## Reference\n<reference>{reference}</reference>\n\n"
            "## AI-generated Response\n<response>{response}</response>\n\n"
            f"# Output format\n{JUDGE_OUTPUT_FORMAT}")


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


def judge_answers(results: list[CaseResult], project: str, region: str, credentials,
                  judge_model_id: str) -> JudgeVerdicts:
    """Score the given (answered) cases with the evaluation service."""
    import pandas as pd  # installed with the SDK's "evaluation" extra

    client_class, types = _import_sdk()
    client = client_class(project=project, location=region, credentials=credentials)
    quality_metric = types.LLMMetric(
        name=QUALITY_METRIC_NAME,
        prompt_template=build_judge_prompt_template(),
        judge_model=judge_model_resource(project, region, judge_model_id),
    )
    answers = pd.DataFrame({
        "prompt": [result.case.prompt for result in results],
        "response": [result.turn.answer_text for result in results],
        "reference": [result.judge_reference for result in results],
    })
    dataset = types.EvaluationDataset(eval_dataset_df=answers, candidate_name=CANDIDATE_NAME)
    evaluation = client.evals.evaluate(dataset=dataset, metrics=[quality_metric])
    return _read_verdicts(evaluation, case_ids=[result.case.case_id for result in results])


def _read_verdicts(evaluation, case_ids: list[str]) -> JudgeVerdicts:
    """Read per-case scores defensively (getattr everywhere): field names are not documented.
    Verified on SDK 2.12.0: eval_case_results[].response_candidate_results[].metric_results[name]
    with .score, .explanation, .error_message."""
    verdicts = JudgeVerdicts(raw_result=str(evaluation)[:MAX_RAW_RESULT_CHARS])
    for metric_summary in getattr(evaluation, "summary_metrics", None) or []:
        verdicts.summary[getattr(metric_summary, "metric_name", "?")] = \
            getattr(metric_summary, "mean_score", None)

    for position, case_result in enumerate(getattr(evaluation, "eval_case_results", None) or []):
        case_id = case_ids[getattr(case_result, "eval_case_index", position)]
        for candidate in getattr(case_result, "response_candidate_results", None) or []:
            metric = (getattr(candidate, "metric_results", None) or {}).get(QUALITY_METRIC_NAME)
            if metric is None:
                continue
            verdicts.scores[case_id] = getattr(metric, "score", None)
            reason = getattr(metric, "explanation", None) or getattr(metric, "error_message", None)
            verdicts.explanations[case_id] = (reason or "")[:MAX_EXPLANATION_CHARS]
    return verdicts
