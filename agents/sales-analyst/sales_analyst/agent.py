"""
SERVICE : ADK agent (Python) — runs on Cloud Run (5a), Agent Runtime (5b), GKE (5c)
LAYER   : Agent
WHY     : One small, real agent: answers questions about team A's orders.
            - DATA : a BigQuery tool, run as the agent's OWN service account (agt-sales-analyst),
                     which can read team A's dataset and nothing else (Phase 1 + modules/tenant).
            - MODEL: only through the platform LLM gateway (Phase 4), in the OpenAI format
                     (ADR-008). The agent has NO Google model permissions; the gateway key is its
                     only way to a model. The key arrives as an environment variable that the
                     runtime (Cloud Run, Agent Runtime) fills from Secret Manager, so it never
                     appears in code, image or git.
          The code is the same on every runtime: only the environment variables differ.
"""
import os

import httpx
import litellm
from google.adk.agents import Agent
from google.adk.models.lite_llm import LiteLlm
from google.cloud import bigquery

PROJECT = os.environ.get("TEAM_PROJECT_ID", "")
DATASET = os.environ.get("SALES_DATASET", "team_a_sales")

# POC ONLY: the Apigee eval instance's certificate doesn't match our private name
# llm.platform.internal, so certificate checks are switched off for model calls.
# Production: a real certificate for the gateway hostname (e.g. from a private CA).
litellm.ssl_verify = False


def orders_by_status() -> dict:
    """Returns how many orders exist in each status (for example Shipped, Complete, Cancelled).

    Use this tool for any question about numbers of orders or order status.
    """
    client = bigquery.Client(project=PROJECT)
    sql = f"SELECT status, orders FROM `{PROJECT}.{DATASET}.orders_by_status` ORDER BY orders DESC"
    rows = client.query(sql).result()
    return {"rows": [{"status": r["status"], "orders": r["orders"]} for r in rows]}


def egress_check() -> dict:
    """Checks which network destinations this agent can reach. Use it only when the user asks for
    an egress check or a network check.
    """
    # POC proof only (5b): Agent Runtime has no web server of ours, so main.py's /debug/egress
    # doesn't exist there. Same fixed targets, no user input. Off unless DEBUG_EGRESS_TOOL=1.
    targets = {
        "internet (pypi.org)": "https://pypi.org/simple/",
        "gateway (llm.platform.internal)": os.environ["LLM_GATEWAY_URL"],
    }
    results = {}
    for name, url in targets.items():
        try:
            r = httpx.get(url, timeout=5, verify=False)
            results[name] = f"reachable (HTTP {r.status_code})"
        except Exception as e:  # timeout, DNS failure, connection refused...
            results[name] = f"blocked ({type(e).__name__})"
    return results


TOOLS = [orders_by_status]
if os.environ.get("DEBUG_EGRESS_TOOL") == "1":  # remove before production
    TOOLS.append(egress_check)

root_agent = Agent(
    name="sales_analyst",
    model=LiteLlm(
        # "openai/" = speak the OpenAI Chat Completions format. The model name after it is ignored:
        # the gateway replaces it with the model the team's API product allows.
        model="openai/gateway-default",
        api_base=os.environ["LLM_GATEWAY_URL"],  # https://llm.platform.internal/v1/llm
        api_key=os.environ["LLM_GATEWAY_KEY"],   # sent as "Authorization: Bearer <key>"
    ),
    description="Answers questions about team A's orders.",
    instruction=(
        "You are a sales analyst for team A. For any question about orders, call the "
        "orders_by_status tool. Answer briefly and quote the numbers you used."
    ),
    tools=TOOLS,
)
