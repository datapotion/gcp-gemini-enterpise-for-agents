# ADR-011: Agents on Agent Runtime — PSC interface, managed sessions, least-privilege deploy

**Status:** Accepted — 2026-12-15 (5b runbook passed, including memory). Runtime comparison: ADR-012.

## Context
The same `sales-analyst` agent (ADR-009) moves to **Agent Runtime** (Gemini Enterprise Agent
Platform's managed agent hosting, formerly Agent Engine; API resource `reasoningEngines`).
Agent Runtime runs the agent in a **Google-owned project**, not in team-a's VPC. But the gateway is
private (`llm.platform.internal` → PSC endpoint 10.20.0.100 in team-a's VPC, ADR-007), and the agent
must still reach models only through it, with its own identity and key.

## Decision
- **Network: a PSC interface (PSC-I).** Platform creates a network attachment `na-team-a-agents` on a
  dedicated `/28` subnet `snet-team-a-agent-runtime` (10.20.16.0/28) in `vpc-team-a` (`20-network`).
  Each agent is deployed with `psc_interface_config` pointing at it, plus **DNS peering** for
  `platform.internal.` so the gateway name resolves.
  - PSC endpoint (Phase 4): *we* reach into a Google-managed service. PSC interface (5b): a
    Google-managed service reaches into *our* VPC. Same product family, opposite direction.
  - Attachment uses **`ACCEPT_MANUAL`** (the docs show `ACCEPT_AUTOMATIC`): nothing connects unless accepted.
- **Service agent rights, minimised.** Agent Platform's service agent in team-a gets a custom role
  `networkAttachmentUpdater` (`compute.networkAttachments.get/update`, `compute.regionOperations.get`)
  instead of the documented `roles/compute.networkAdmin` (which could also edit firewall rules and
  routes), plus `roles/dns.peer` (`50-agent-delivery`).
- **Deploy from source files, not a pickled object.** The code is uploaded and imported remotely,
  where the environment variables exist. Pickling locally would capture the gateway key in the
  uploaded artifact. Entrypoint: `sales_analyst/agent_runtime.py` (`app = AdkApp(agent=root_agent)`).
- **Gateway key**: a Secret Manager reference in `env_vars`, read at startup by `agt-sales-analyst`
  (same secret and IAM as 5a).
- **Sessions: managed** by Agent Runtime. The agent SA gets `roles/aiplatform.sessionEditor` (write:
  create/update/delete, append events) **and** `roles/aiplatform.sessionViewer` (read). Editor alone
  failed on the first run: `create_session` creates, then reads the session back, and got
  `aiplatform.sessions.get denied`. Neither role carries model access.
- **Memory: built-in Memory Bank** (added after sessions worked). Sessions remember within one
  conversation; memory keeps facts about a user across conversations. The agent reads memories with
  `PreloadMemoryTool` each turn and hands its latest events to Memory Bank after each turn
  (`after_agent_callback`). Agent SA gets `roles/aiplatform.memoryUser`. On only where
  `ENABLE_MEMORY=1` (Agent Runtime), not on Cloud Run.
- **Who deploys**: `sa-deploy-team-a` (ADR-010) with a **custom role** `agentRuntimeDeployer`
  (`aiplatform.reasoningEngines.create/get/list/update/delete`), not `roles/aiplatform.user`, which
  would let the tenant pipeline call models directly and bypass the gateway.
- **Cost**: `min_instances = 0` (Agent Runtime's default is 1, billed while idle), `max_instances = 1`.

## Consequences
- No container, no web server, no image build of ours: Agent Runtime builds from source. Less to
  own; less control over the image (base image, OS packages, build time).
- Two network directions to explain: Phase 4's PSC endpoint for clients → Apigee, PSC-I for
  Agent Runtime → our VPC. The attachment's subnet needs room for one interface per agent instance.
- Agent Runtime has **no internet egress** by design: our firewall isn't what blocks it here. To give
  agents internet access you'd add a proxy in the VPC (the docs' pattern); we don't.
- A PSC interface can't be added to or changed on an existing agent: recreate it.
- Session IAM is project-wide: any agent SA in team-a can read any team-a session. Per-user scoping
  needs IAM Conditions on `aiplatform.googleapis.com/sessionUserId`.
- Least-privilege role sets are not proven until the first deploy; missing permissions are added
  when found, as in 5a.
- Not yet observed: whether BigQuery calls from Agent Runtime go through our VPC or Google's network
  (the docs don't say). With VPC-SC enforced (ADR-006) this matters; to verify in 5b.

- **Memory generation bypasses the gateway.** Memory Bank extracts facts with its own Gemini model
  (default `gemini-3.5-flash`) and embeds them (`text-embedding-005`), called by Google's service,
  not by our agent through Apigee. The user's words reach a model with no gateway key, no quota, no
  token record and no Model Armor check. Accepted for the POC; in production: pin the generation
  model in `memory_bank_config`, check whether Model Armor floor settings cover it (unverified),
  count its cost apart
  (Phase 8), and decide per tenant whether memory is allowed at all. Interview point: a managed
  feature can quietly add a model path your gateway doesn't see.

## Alternatives considered
- **No PSC-I; expose the gateway publicly** (internet-facing Apigee + key): simplest for Agent
  Runtime, but the gateway would accept calls from anywhere with a key, and Phase 4's private design
  is gone.
- **Agent Gateway (`agent_gateway_config`) instead of PSC-I**: Google's managed egress governance for
  agents; the two can't be combined. Revisit with the Phase 6 registries.
- **Terraform `google_vertex_ai_reasoning_engine`**: possible, but agent releases are the tenant's
  (ADR-010) and change often; same reasoning as `gcloud run deploy` in ADR-009.
- **`roles/aiplatform.user` for the deployer**: the documented role, but it includes model access.
- **Container deploy of the 5a image**: reuses the image, but Agent Runtime's container contract
  differs from our ADK web server; source deploy is the documented ADK path.
