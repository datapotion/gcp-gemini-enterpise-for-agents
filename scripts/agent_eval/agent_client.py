"""
SERVICE : Agent Runtime REST API (reasoningEngines :query / :streamQuery)
LAYER   : Evaluation — the agent under test
WHY     : The eval is BLACK-BOX: it calls the deployed agent through its API, exactly like a
          client, so runtime, IAM, network, gateway and guardrails are all part of what is tested.
          Same calls as scripts/agent-ask-agentruntime.sh, in Python.
          HTTP 200 does NOT mean success: Agent Runtime opens the stream with 200, and a later
          failure (a guardrail block, a model error) arrives as an EVENT in the stream (5b
          break-it 2). So errors are collected from the events, not only from the status code.
"""
import json
import sys
import time
from dataclasses import dataclass, field

import requests
from google.auth.transport.requests import AuthorizedSession

# Tools ADK may run on its own (memory preload): not part of the behaviour we score.
IGNORED_TOOLS = {"preload_memory", "load_memory"}

# (connect, read): read = longest silence allowed between bytes of the stream. Above the gate's
# latency limit, so a slow answer is still measured (and fails latency) instead of cut off.
STREAM_TIMEOUT_SECONDS = (10, 180)

MAX_ERROR_CHARS = 500
MAX_RAW_LINE_CHARS = 300


@dataclass
class AgentTurn:
    """What one question produced."""
    answer_text: str = ""
    tools_called: list[str] = field(default_factory=list)  # in call order
    errors: list[str] = field(default_factory=list)
    http_status: int | None = None
    latency_seconds: float = 0.0


class AgentRuntimeClient:
    def __init__(self, http: AuthorizedSession, project: str, region: str, display_name: str):
        self.http = http
        self.resource_name = self._find_agent(project, region, display_name)
        self.agent_url = f"https://{region}-aiplatform.googleapis.com/v1/{self.resource_name}"

    def _find_agent(self, project: str, region: str, display_name: str) -> str:
        """Agent Runtime gives agents numeric IDs: look ours up by display name."""
        location_url = (f"https://{region}-aiplatform.googleapis.com/v1/"
                        f"projects/{project}/locations/{region}")
        agents = self.http.get(f"{location_url}/reasoningEngines").json().get("reasoningEngines", [])
        matching = [agent for agent in agents if agent.get("displayName") == display_name]
        if not matching:
            sys.exit(f"!! no Agent Runtime agent named {display_name} in {project}/{region}")
        return matching[0]["name"]

    def _call_method(self, class_method: str, method_input: dict) -> dict:
        """:query = one JSON answer (sessions); used for everything except the question itself."""
        response = self.http.post(f"{self.agent_url}:query",
                                  json={"class_method": class_method, "input": method_input})
        response.raise_for_status()
        return response.json().get("output", {})

    def create_session(self, user_id: str) -> str:
        return self._call_method("async_create_session", {"user_id": user_id})["id"]

    def delete_session(self, user_id: str, session_id: str) -> None:
        try:
            self._call_method("async_delete_session", {"user_id": user_id, "session_id": session_id})
        except Exception:
            pass  # tidy-up only: a leftover session doesn't affect the result

    def ask(self, user_id: str, session_id: str, question: str) -> AgentTurn:
        """One turn through :streamQuery. Collects answer text, tool calls, errors, latency."""
        turn = AgentTurn()
        started_at = time.time()
        request_body = {"class_method": "async_stream_query",
                        "input": {"user_id": user_id, "session_id": session_id, "message": question}}
        try:
            with self.http.post(f"{self.agent_url}:streamQuery?alt=sse", json=request_body,
                                stream=True, timeout=STREAM_TIMEOUT_SECONDS) as stream:
                turn.http_status = stream.status_code
                if stream.status_code != 200:
                    turn.errors.append(f"HTTP {stream.status_code}")
                for raw_line in stream.iter_lines(decode_unicode=True):
                    _read_stream_line(raw_line, turn)
        except requests.exceptions.RequestException as error:
            # A hung or dropped call fails THIS case (an unexpected error), not the whole run.
            turn.errors.append(f"no answer: {type(error).__name__} after "
                               f"{round(time.time() - started_at)}s")
        turn.latency_seconds = round(time.time() - started_at, 1)
        return turn


# ---- stream parsing: one SSE line ("data: {...}") or bare JSON line = one event -----------------
def _read_stream_line(raw_line: str | None, turn: AgentTurn) -> None:
    line = (raw_line or "").removeprefix("data: ").strip()
    if not line:
        return
    try:
        event = json.loads(line)
    except json.JSONDecodeError:
        turn.errors.append(line[:MAX_RAW_LINE_CHARS])
        return
    if not isinstance(event, dict):
        return
    turn.errors.extend(_errors_in_event(event))
    _collect_tool_calls_and_text(event, turn)


def _errors_in_event(event: dict) -> list[str]:
    """Two error shapes seen in 5b: ADK's {"error": ...} and Agent Runtime's error_code/errorCode."""
    errors = []
    if event.get("error"):
        errors.append(json.dumps(event["error"])[:MAX_ERROR_CHARS])
    if event.get("error_code") or event.get("errorCode"):
        message = event.get("error_message") or event.get("errorMessage") or event.get("message")
        errors.append(str(message)[:MAX_ERROR_CHARS])
    return errors


def _collect_tool_calls_and_text(event: dict, turn: AgentTurn) -> None:
    parts = (event.get("content") or {}).get("parts", []) or []
    for part in parts:
        tool_call = part.get("function_call") or part.get("functionCall")
        if tool_call and tool_call.get("name") not in IGNORED_TOOLS:
            turn.tools_called.append(tool_call.get("name"))
        if part.get("text") and not part.get("thought"):  # skip the model's thinking, keep the answer
            turn.answer_text += part["text"]
