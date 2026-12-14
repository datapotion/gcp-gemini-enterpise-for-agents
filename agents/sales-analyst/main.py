"""
SERVICE : Web server for the agent (FastAPI app provided by ADK), started by uvicorn
LAYER   : Agent runtime glue (Cloud Run / GKE; Agent Runtime does not need this file)
WHY     : Cloud Run runs containers that answer HTTP. ADK ships a ready API server:
            POST /apps/<app>/users/<user>/sessions/<session>   create a conversation
            POST /run                                           send a message, get the events back
          Sessions are kept IN MEMORY here: they are lost when the instance stops, and two
          instances don't share them (so max-instances is 1 in the deploy script). Agent Runtime
          (5b) provides managed sessions instead — one of the runtime differences.
"""
import os

import httpx
from fastapi import FastAPI
from google.adk.cli.fast_api import get_fast_api_app

AGENTS_DIR = os.path.dirname(os.path.abspath(__file__))  # contains the sales_analyst package

app: FastAPI = get_fast_api_app(agents_dir=AGENTS_DIR, web=False)


@app.get("/debug/egress")
def egress_check() -> dict:
    """POC proof only: what can this container reach? Fixed targets, no user input.

    With Direct VPC egress = all-traffic, the public internet (pypi.org) must be BLOCKED by
    Phase 3's firewall, while the gateway stays reachable. Remove before production.
    """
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
