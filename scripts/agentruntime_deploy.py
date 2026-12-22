"""
SERVICE : Agent Runtime (Gemini Enterprise Agent Platform; API resource name: reasoningEngines)
LAYER   : Agent runtime — agent release (5b). Started by scripts/agent-deploy-agentruntime.sh.
WHY     : Deploys agents/<agent> to Agent Runtime in team-a. Every config key is a platform decision:
            source files      the CODE is uploaded and imported remotely, where the env vars exist.
                              (A pickled object would freeze the gateway key into the upload.)
            service_account   the agent's OWN identity (agt-<agent>), same as on Cloud Run
            env_vars          gateway URL + key; the key is a Secret Manager REFERENCE, read at
                              startup by the agent's SA (the only reader of that secret)
            psc_interface     a network interface in team-a's VPC, through the network attachment
                              (20-network), so the agent reaches the PRIVATE gateway 10.20.0.100
            dns_peering       llm.platform.internal is resolved by team-a's private zone
            min_instances 0   Agent Runtime's default is 1 = billed even when nobody asks anything
            max_instances 1   POC: one instance is plenty and caps the cost
          WHO deploys: team-a's deploy identity (sa-deploy-team-a), impersonated, exactly like 5a.
          Create if the agent doesn't exist (by display name), else update.
          Phase 7b: --variant candidate deploys "<agent>-candidate" from the same source, with its OWN
          identity (agt-<agent>-candidate) and gateway key: the PR pipeline evaluates it before release.
"""
import argparse
import os
import sys

import google.auth
from google.auth import impersonated_credentials

S = {"type": "string"}


def method(name: str, api_mode: str, props: dict, required: list) -> dict:
    return {"name": name, "api_mode": api_mode,
            "parameters": {"type": "object", "properties": props, "required": required}}


# The operations Agent Runtime exposes for an ADK agent (AdkApp). With source files we declare
# them ourselves (a pickled object would let the SDK inspect them).
# async_search_memory: lets YOU look into the agent's Memory Bank for a user (runbook 5b, memory).
CLASS_METHODS = [
    method("async_stream_query", "async_stream", {"message": S, "user_id": S, "session_id": S}, ["message", "user_id"]),
    method("async_create_session", "async", {"user_id": S}, ["user_id"]),
    method("async_list_sessions", "async", {"user_id": S}, ["user_id"]),
    method("async_get_session", "async", {"user_id": S, "session_id": S}, ["user_id", "session_id"]),
    method("async_delete_session", "async", {"user_id": S, "session_id": S}, ["user_id", "session_id"]),
    method("async_search_memory", "async", {"user_id": S, "query": S}, ["user_id", "query"]),
]


def sdk_runtimes(project: str, location: str, creds):
    """The SDK is mid-rename (vertexai -> agentplatform, agent_engines -> runtimes): accept both."""
    try:
        import agentplatform as sdk  # type: ignore
    except ImportError:
        import vertexai as sdk
    # credentials= is required: without it the SDK would silently deploy as YOU (your ADC).
    client = sdk.Client(project=project, location=location, credentials=creds)
    runtimes = getattr(client, "runtimes", None) or getattr(client, "agent_engines", None)
    if runtimes is None:
        sys.exit("!! this SDK version has neither client.runtimes nor client.agent_engines")
    print(f">> SDK: {sdk.__name__} {getattr(sdk, '__version__', '?')}, "
          f"client.{'runtimes' if hasattr(client, 'runtimes') else 'agent_engines'}")
    return runtimes


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("agent")
    p.add_argument("--project", required=True)
    p.add_argument("--region", required=True)
    p.add_argument("--deploy-as", default="", help="service account to impersonate; empty = you")
    p.add_argument("--source-dir", required=True)
    p.add_argument("--variant", default="",
                   help="e.g. candidate: deploys <agent>-<variant> from the SAME source (Phase 7b)")
    a = p.parse_args()
    # Phase 7b: a variant is a separate agent (own display name, identity and gateway key) built
    # from the same source package. The package name always comes from the base agent.
    display_name = f"{a.agent}-{a.variant}" if a.variant else a.agent

    creds, _ = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
    if a.deploy_as:
        creds = impersonated_credentials.Credentials(
            source_credentials=creds, target_principal=a.deploy_as,
            target_scopes=["https://www.googleapis.com/auth/cloud-platform"])
    runtimes = sdk_runtimes(a.project, a.region, creds)

    package = a.agent.replace("-", "_")  # source package: sales-analyst -> sales_analyst
    config = {
        "display_name": display_name,
        "description": f"{display_name} (team-a), deployed by scripts/agent-deploy-agentruntime.sh",
        "source_packages": [package, "requirements-agentruntime.txt"],
        "entrypoint_module": f"{package}.agent_runtime",
        "entrypoint_object": "app",
        "requirements_file": "requirements-agentruntime.txt",
        "class_methods": CLASS_METHODS,
        "agent_framework": "google-adk",
        "service_account": f"agt-{display_name}@{a.project}.iam.gserviceaccount.com",
        "env_vars": {
            "LLM_GATEWAY_URL": "https://llm.platform.internal/v1/llm",
            "LLM_GATEWAY_KEY": {"secret": f"llm-gateway-key-{display_name}", "version": "latest"},
            "TEAM_PROJECT_ID": a.project,
            "SALES_DATASET": "team_a_sales",
            "LITELLM_LOCAL_MODEL_COST_MAP": "True",  # no internet here either: don't fetch prices
            "DEBUG_EGRESS_TOOL": "1",                # POC proof tool (agent.py); remove for prod
            "ENABLE_MEMORY": "1",                    # Memory Bank: read + write memories (agent.py)
            # Phase 8 (ADR-015): OpenTelemetry traces, logs and metrics from the ADK app into the
            # agent's project (Cloud Trace via the Telemetry API). Spans: invoke_agent,
            # execute_tool, generate_content, with token counts.
            "GOOGLE_CLOUD_AGENT_ENGINE_ENABLE_TELEMETRY": "true",
            "OTEL_SEMCONV_STABILITY_OPT_IN": "gen_ai_latest_experimental",
            # Prompts and answers are NOT captured on purpose: they can hold personal data, and
            # traces are readable by anyone with trace access in the project. Turning it on
            # (OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT) is a privacy decision, not a
            # debugging switch.
        },
        "psc_interface_config": {
            "network_attachment": f"projects/{a.project}/regions/{a.region}/networkAttachments/na-team-a-agents",
            "dns_peering_configs": [{
                "domain": "platform.internal.",
                "target_project": a.project,
                "target_network": "vpc-team-a",
            }],
        },
        "min_instances": 0,
        "max_instances": 1,
        "labels": {"team": "team-a", "agent": a.agent, "variant": a.variant or "prod",
                   "managed-by": "script"},
    }

    os.chdir(a.source_dir)  # source_packages are paths relative to the agent's folder

    existing = [r for r in runtimes.list()
                if getattr(r.api_resource, "display_name", "") == display_name]
    print(f">> {'updating' if existing else 'creating'} {display_name} as {a.deploy_as or 'you'} "
          f"(5-15 min: Agent Runtime builds an image from the source, then starts it)")
    if existing:
        # A PSC interface can't be changed on an existing agent: leave it out of the update, so the
        # update touches only what may change (code, env vars, scaling, methods).
        config.pop("psc_interface_config")
        remote = runtimes.update(name=existing[0].api_resource.name, config=config)
    else:
        remote = runtimes.create(config=config)

    print(f">> deployed: {remote.api_resource.name}")
    print(f"   ask it:  bash scripts/agent-ask-agentruntime.sh {display_name} \"How many orders are in each status?\"")


if __name__ == "__main__":
    main()
