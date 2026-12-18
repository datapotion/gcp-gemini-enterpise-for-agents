# ADR-014: Registries — Agent Registry as the catalog, entries as code, models stay at the gateway

**Status:** Accepted — 2026-12-18 (runbook 6a: central catalog written by the pipeline, read per identity; local catalog auto-registers plain ADK agents).

## Context
Clients ask "how do teams find the agents, tools and endpoints that already exist, and how does the
platform know what is running?" The README left the product open: a native Agent Platform registry
if one exists, else Apigee API hub or our own catalog. Since 2026 Gemini Enterprise Agent Platform
has **Agent Registry**: one catalog for agents, MCP servers, tools, endpoints and skills, with gcloud
(`gcloud agent-registry`), Terraform (`google_agent_registry_service`, provider 7.39+) and IAM roles
(`agentregistry.viewer|user|editor|admin`). Catalog entries and searches are free.

Constraints from earlier phases: no organisation (ADR-001); one tenant project per team (ADR-004);
the platform owns the rails, tenants own their agents (ADR-010).

## Decision
- **Agent Registry is the catalog** for agents, endpoints and (later) MCP tool servers.
- **Two levels:**
  - **Local**: the API is on in every tenant project (`modules/tenant`), so Agent Runtime agents
    there are registered automatically, visible to that project only. Verified: plain ADK agents
    too (type `CUSTOM`, no skills), backfilled for agents deployed before the API was on, with
    their URLs, framework and **runtime identity** (`agt-*`), updated on every deploy.
  - **Central**: the platform project's registry, the catalog every team reads. Automatic
    aggregation across projects needs a **management boundary** on a folder or organisation; without
    one, the platform registers entries **as code** (`stacks/60-registry/catalog.tf`).
- **Write only through the pipeline**: `agentregistry.editor` for the Terraform CI identity (granted
  by a human in bootstrap). Tenants get `agentregistry.viewer` on the central catalog. A new entry
  is a PR the platform reviews, like any other platform change.
- **First entries**: the LLM gateway as an **Endpoint** (where model calls go), team-a's
  `sales-analyst` as an **Agent** (`NO_SPEC`: URL and description only). Candidates are not
  registered: they are scratch deployments (ADR-013).
- **Models are not registry entries.** The gateway pins the model per route (ADR-007/008); Model
  Garden is the menu of what could be enabled. Agent Registry has no model resource. (Vertex Model
  Registry exists for custom and tuned models: out of scope, no tuning here.)
- **A2A deferred.** An A2A agent card would give the registry skills that other agents can search.
  On Agent Runtime an A2A agent uses the `A2aAgent` wrapper, which replaces the ADK app: no
  `stream_query`, and sessions / Memory Bank are not documented for it. Converting prod would break
  the eval gate (7b) and Memory Bank (5b). Option kept: a separate `sales-analyst-a2a` variant, like
  the candidate, when agent-to-agent discovery is needed.

## Consequences
- **Manual entries drift.** The registry neither checks URLs nor follows the agent. Our prod ID is
  stable (the release updates the agent in place), but a rename or re-create leaves a dead entry
  until `catalog.tf` changes. Production: auto-registration with a management boundary, or the
  release pipeline updates the entry after each deploy. Without an org, a middle way: a scheduled job
  copies selected entries from each local catalog (which never drift) into the central one.
- **No versioning** in the registry; git is the history of the catalog.
- **Viewer sees every entry** in the central catalog, other tenants' included. Descriptions and URLs
  must hold nothing secret; access stays with IAM, network and gateway keys.
- **Owners can still write by hand** (break-it 1); Terraform won't see those entries. Production:
  editor for the pipeline only, owners rare and audited.
- Two places to look until there is an organisation: local (auto) and central (curated).

## Alternatives considered
- **Apigee API hub**: a catalog of APIs (specs, versions, lifecycle, linting). Strong for the
  *APIs* behind tools; it syncs MCP servers into Agent Registry by default. Use it next to the
  registry for API governance, not instead of it for agents.
- **Own catalog** (a BigQuery table or Firestore collection filled by CI): full control, any fields,
  versioned. But nothing else reads it: Agent Gateway, ADK's `AgentRegistry` client and the console
  topology all read Agent Registry.
- **No central catalog** (local registries only): zero work, but every team must know which project
  to look in, which is the problem a catalog solves.

## Not built, noted: Agent Gateway
Google's **Agent Gateway** is the enforcement point for agent traffic (client→agent and
agent→anywhere). Before routing it asks Agent Registry whether the destination is registered,
checks IAM and applies Model Armor. Our Apigee gateway does this for **model** traffic only. A
client could run both: Apigee for model calls (keys, quotas, token cost), Agent Gateway for which
tools and agents an agent may reach. Cross-project setups need the agent, gateway and endpoint in
one region; client→agent gateways need agent and gateway in the same project. Revisit when an agent
calls tools outside its own project.
