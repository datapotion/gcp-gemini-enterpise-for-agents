"""
# Phase 7b test PR: a harmless change that goes through the eval gate.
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

# ---- Memory (5b, Agent Runtime only: ENABLE_MEMORY=1) ------------------------------------------
# SESSIONS remember within ONE conversation. MEMORY carries facts ACROSS conversations
# ("this user only cares about returns"), per user. On Agent Runtime, AdkApp wires the built-in
# Memory Bank automatically. Two pieces here:
#   READ : PreloadMemoryTool fetches this user's memories at the start of every turn.
#   WRITE: after each turn, the latest events go to Memory Bank, which EXTRACTS facts in the
#          background with ITS OWN Gemini model, on Google's side: NOT through our gateway, so no
#          gateway key, quota, token count or Model Armor check on that call (ADR-011).
# Off on Cloud Run (5a): its in-memory memory service would forget everything on restart.
AFTER_AGENT = None
if os.environ.get("ENABLE_MEMORY") == "1":
    from google.adk.tools.preload_memory_tool import PreloadMemoryTool

    TOOLS.append(PreloadMemoryTool())

    async def remember_latest_turn(callback_context) -> None:
        """Send the last few events of the conversation to Memory Bank (generation runs in the background)."""
        if hasattr(callback_context, "add_events_to_memory"):  # newer ADK: the documented way
            await callback_context.add_events_to_memory(events=callback_context.session.events[-5:])
        else:  # older ADK: hand over the whole session
            ctx = callback_context._invocation_context
            await ctx.memory_service.add_session_to_memory(ctx.session)
        return None

    AFTER_AGENT = remember_latest_turn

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
        "orders_by_status tool. Answer briefly and quote the numbers you used. If a question is not about team A's orders, say in one sentence that you only answer questions "
    "about team A's orders, and call no tool."
        + (" If you remember something about this user from earlier conversations (for example "
           "which statuses they care about), take it into account." if AFTER_AGENT else "")
    ),
    tools=TOOLS,
    after_agent_callback=AFTER_AGENT,
)
