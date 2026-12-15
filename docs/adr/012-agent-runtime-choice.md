# ADR-012: Choosing an agent runtime — Agent Runtime vs Cloud Run vs GKE

**Status:** Accepted — 2026-12-15. Cloud Run (5a) and Agent Runtime (5b) measured; GKE (5c) reasoned,
not built.

## Context
The same `sales-analyst` agent (ADK + LiteLLM → gateway, one BigQuery tool) ran on Cloud Run
(ADR-009) and Agent Runtime (ADR-011) with the same code, identity (`agt-sales-analyst`), gateway key
and guardrails. Clients ask which runtime to standardise on. The answer depends on the client, so
this ADR records the trade-offs and a default, not one winner.

## What stayed the same on every runtime
This is the point of the platform design, and the first thing to say in an interview:
- **Identity**: one service account per agent (Workload Identity maps it on GKE).
- **Model access**: only through the gateway (key per agent, quota, Model Armor, logs). The runtime
  never gets model permissions.
- **Data access**: BigQuery grants on the team dataset; the perimeter (Phase 3) applies to all three.
- **Agent code**: unchanged; only environment variables and the entrypoint wrapper (`AdkApp`) differ.

## Comparison
| | Agent Runtime (5b, measured) | Cloud Run (5a, measured) | GKE Autopilot (5c, theory) |
|---|---|---|---|
| What you run | Python source; Google builds and hosts it | A container image | Containers + the cluster |
| Ops effort | Lowest | Low | High: upgrades, node pools, policies |
| Runs in | Google's project; reaches our VPC via **PSC interface** | Our project; **Direct VPC egress** | Our VPC natively (pod IPs) |
| Sessions | **Managed** (`sessionEditor` + `sessionViewer`) | In memory → 1 instance, or bring a store | In memory, or bring a store |
| Long-term memory | **Memory Bank** built in (model calls bypass the gateway) | Bring your own, or call Memory Bank as a service | Same as Cloud Run |
| Scale to zero | Yes if `min_instances=0` (**default is 1**: billed when idle) | Yes, default | Not by default (KEDA/Knative); cluster fee stays |
| Cold start | Not measured | Measured in 5a (test E): first call slower | Pods usually warm; GPU models slow to load |
| Deploy | SDK (no gcloud command); PSC config can't change after create | `gcloud run deploy`, image tag = commit | `kubectl`/Helm/GitOps |
| Error seen by a streaming caller (blocked prompt) | HTTP 200, then an error **event** (reason visible since proxy rev 6) | HTTP 500 | Whatever the app returns |
| Self-hosted models (Gemma, vLLM) | No | Possible (Cloud Run GPU) | **Yes**: GPU/TPU node pools |
| Sidecars, mesh, custom networking | No | Limited | Yes |
| Portability | Lowest (Google API, `reasoningEngines`) | Medium (any container) | Highest (Kubernetes) |
| Fits the Gemini Enterprise app (Phase 9) | Most direct path | Via A2A/HTTP | Via A2A/HTTP |

## Decision (the platform's default)
- **Default: Agent Runtime** for conversational agents. Sessions, memory and scaling come built in,
  and tenants need no container skills. Platform guardrails: `min_instances=0` unless an SLO needs a
  warm instance, PSC interface into the tenant VPC, least-privilege deploy role.
- **Cloud Run** when the agent is really an API or a job: no conversation state, custom HTTP routes,
  non-Python code, or a team already shipping containers. Add an external session store if it
  needs state across instances.
- **GKE** only where a Kubernetes platform already exists, or for what the managed runtimes can't do:
  self-hosted models, sidecars, mesh, strict portability. Every model it hosts still goes behind the
  gateway.

## Decision guide (ask the client, in this order)
1. Do you already run a Kubernetes platform with a team behind it? → GKE is on the table.
2. Do you need to host your own model? → GKE (or Cloud Run GPU); the agent itself can still run elsewhere.
3. Is it a chat-style agent with users coming back? → Agent Runtime (sessions + Memory Bank).
4. Is it stateless, event-driven or part of an existing service? → Cloud Run.
5. Is portability off Google Cloud a hard requirement? → containers (Cloud Run first, GKE if needed).

## Consequences
- Platform supports two runtimes for real (Agent Runtime, Cloud Run); GKE is documented, not offered.
- Memory Bank's model calls bypass the gateway: cost and guardrail visibility must come from
  Agent Platform's own logs and billing (Phase 8).
- Tenants on Agent Runtime depend on SDK changes (the SDK module name changed during this POC):
  pin the SDK version (we pin `google-cloud-aiplatform==2.12.0`).
- A streaming runtime hides failures behind HTTP 200: callers and monitoring must read error events.

## Alternatives considered
- **One runtime for everything**: simpler to operate, but either forces containers on teams that just
  want an agent (Cloud Run/GKE) or blocks custom workloads (Agent Runtime).
- **GKE as the default** (common at companies with a strong Kubernetes team): most control and
  portability, highest ops cost; managed sessions and memory must be built or bought.
- **Build and run GKE in this POC**: skipped for cost and time; the interview value is in the
  comparison, and the identity and gateway pattern is the one proven on Cloud Run.
