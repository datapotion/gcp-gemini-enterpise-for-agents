# Phase 6 — Registries (Agent Registry)

## What you are building, in plain words
A **catalog**: one place where a team (or another agent) can find out which agents and endpoints
exist, what they do, who owns them and where to call them. It answers "what is there?", not
"who may call it?": access is still IAM, the network and the gateway key.

| Registry | What it lists | Where it lives in this POC | Data-engineering analogy |
|---|---|---|---|
| **Agent Registry** (Agent Platform) | Agents, MCP servers (tool servers), endpoints, skills | Built here: 6a | Dataplex / a data catalog |
| Artifact Registry | Container images | Built in 5a (`agents` repo) | A jar repository |
| Models | No registry entries: the gateway pins the model, Model Garden is the menu | Phase 4 gateway | The approved-engines list |

**6a** (this runbook): a central catalog in the platform project, written as Terraform, plus the
local catalog each tenant project gets for free. A2A agent cards (richer entries other agents can
search by skill) are deferred: see ADR-014.

## The ideas (read first)
- **Two catalogs, because we have no organisation.**
  ```
  team-a project                                  platform project (central catalog)
  ┌──────────────────────────────┐               ┌──────────────────────────────────────┐
  │ Agent Registry (local)       │   no org =    │ Agent Registry                       │
  │  sales-analyst      (auto)   │   no automatic│  llm-gateway          Endpoint  (TF) │
  │  sales-analyst-candidate     │ ─────X──────▶ │  team-a-sales-analyst Agent     (TF) │
  │  only team-a sees these      │   copy        │  read by sa-deploy-team-a (viewer)   │
  └──────────────────────────────┘               └──────────────────────────────────────┘
  ```
  - **Local**: every project with the API on has its own registry. Agent Runtime agents in it are
    registered automatically, plain ADK agents included (proof C). Only that project's users see them.
  - **Central**: to see *other* projects' agents automatically, the registry needs a **management
    boundary**, set on a folder or organisation. We have neither (ADR-001), so the platform copies
    entries into its own registry **by hand, as code** (`stacks/60-registry/catalog.tf`). Third time
    the missing organisation shapes the design (VPC-SC in Phase 3, cross-project triggers in 7b).
- **A Service is what you write; Agents, MCP servers and Endpoints are what people read.** The
  Terraform resource `google_agent_registry_service` creates a Service; the registry turns it into a
  read-only Agent (`agent_spec`), MCP server (`mcp_server_spec`) or Endpoint (`endpoint_spec`).
- **Manual entries are metadata, not a live link.** The registry doesn't check the URL, and nothing
  updates the entry when the agent changes (break-it 1).
- **Catalog ≠ access.** Being listed lets you *find* the gateway; calling it still needs the
  private network and a gateway key. Viewer on the catalog shows *every* entry: nothing secret goes
  into a description or URL.
- **Cost**: entries and searches are free. Don't register standalone **skills**: their security
  scanning is billed per token from 2027-01-01.

| You create | Where | Why |
|---|---|---|
| `agentregistry.editor` for `sa-cloudbuild-terraform` | platform (`bootstrap/ci_service_account.tf`) | Only the pipeline writes the catalog; a human raises its rights |
| Agent Registry API in team-a | `modules/tenant` | Each tenant gets its local catalog |
| Agent Registry API in platform + viewer for `sa-deploy-team-a` | `stacks/60-registry/main.tf` | The central catalog; team-a can read, not write |
| `llm-gateway` (Endpoint), `team-a-sales-analyst` (Agent) | `stacks/60-registry/catalog.tf` | The first two entries a new team needs |

## Steps (Cloud Shell)
```bash
cd ~/AgenticAI/gcp-gemini-enterpise-for-agents && source config/poc.env
git fetch && git checkout phase-6a-registry && git pull
gcloud components update --quiet 2>/dev/null || true    # Cloud Shell's gcloud: make sure 'agent-registry' exists
gcloud agent-registry --help >/dev/null && echo "gcloud agent-registry OK"
```

**1. Bootstrap (human)**: the pipeline may write the catalog.
```bash
cd terraform/bootstrap && terraform plan     # expect 1 to add: agentregistry.editor for sa-cloudbuild-terraform
terraform apply && cd ../..
```

**2. The prod agent's ID** goes into the catalog (the one manual fact in this phase):
```bash
curl -sS -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  "https://$REGION-aiplatform.googleapis.com/v1/projects/$TEAM_A_PROJECT_ID/locations/$REGION/reasoningEngines" \
  | jq -r '.reasoningEngines[] | "\(.displayName)\t\(.name | split("/") | last)"'
```
Take the number next to `sales-analyst` (not the candidate). In
`terraform/stacks/60-registry/catalog.tf` replace `SET-ME` with it, then:
```bash
git commit -am "6a: prod sales-analyst ID in the catalog" && git push
```
(Left as `SET-ME`, the plan stops with "Set local.sales_analyst_engine_id...": a precondition.)

**3. PR → plan → merge → approve the apply.** Expect in the plan:
- `10-tenants`: **1 to add** (the API in team-a)
- `60-registry`: **4 to add** (API, viewer grant, 2 entries)
- every other stack: no changes

## Proof
| # | Command | Expect | Proves |
|---|---|---|---|
| A | `gcloud agent-registry endpoints list --project=$PLATFORM_PROJECT_ID --location=$REGION` and `gcloud agent-registry agents list --project=$PLATFORM_PROJECT_ID --location=$REGION` | `llm-gateway` in the first; `team-a-sales-analyst` in the second, with its description | The central catalog, written by the pipeline |
| B | Same two commands with `--impersonate-service-account=sa-deploy-team-a@$TEAM_A_PROJECT_ID.iam.gserviceaccount.com`; then with `sa-eval-team-a@...` | Deployer: the same lists. Eval identity: **PERMISSION_DENIED** | Read access is granted per identity, like everything else |
| C | `gcloud agent-registry agents list --project=$TEAM_A_PROJECT_ID --location=$REGION` | **Predict first.** Do `sales-analyst` and `sales-analyst-candidate` appear (they are not A2A)? Is `llm-gateway` there? | What the local catalog holds, and that the two catalogs don't merge without an org |
| D | `URL=$(gcloud agent-registry services describe team-a-sales-analyst --project=$PLATFORM_PROJECT_ID --location=$REGION --format='value(interfaces[0].url)'); echo $URL; curl -sS -H "Authorization: Bearer $(gcloud auth print-access-token)" "${URL%:streamQuery}" \| jq .displayName` | `"sales-analyst"` | The catalog's address leads to the real agent (today) |

### Results (2026-12-18)
A, B and D as expected: both central entries listed; the deployer reads them, `sa-eval-team-a` gets
PERMISSION_DENIED; the entry's URL leads to the live `sales-analyst`. D is the check a real
platform schedules: follow every manual entry, alert on a dead URL (drift), because the catalog
gives an address, not access and not a guarantee.

**C answered the open question: plain ADK agents ARE registered automatically.** Team-a's local
catalog lists three agents:

| Entry | Type | What the registry filled in by itself |
|---|---|---|
| `sales-analyst` | `CUSTOM` (not A2A) | `:query` and `:streamQuery` URLs; `Framework: google-adk`; **`RuntimeIdentity: agt-sales-analyst`**; `RuntimeReference` (the reasoningEngine) |
| `sales-analyst-candidate` | `CUSTOM` | the same, with `agt-sales-analyst-candidate` |
| `Workspace Agent` | `A2A_AGENT`, `global` | A Google-built agent present in every project: an agent card with **skills** (`create_presentation`) |

What to read from it:
- **Registration is backfilled and follows the agent.** `sales-analyst` shows `createTime`
  2026-12-15 (its first deploy, days before the API was on) and `updateTime` at its latest
  deploy. Automatic entries can't go stale the way `catalog.tf` can.
- **The automatic entry knows more than our manual one**: which identity runs the agent and which
  framework built it. That is governance data (who acts as what), not just a phone book.
- **Our agents have no skills**: `CUSTOM` entries carry URLs and attributes only. The Workspace Agent
  shows what an A2A card adds: skills other agents can search. That is the deferred A2A step.
- **The candidate is listed too**: the local catalog shows everything deployed, scratch included.
  The central catalog is curated: only what the platform vouches for.
- **The two catalogs stay apart**: `llm-gateway` is not in team-a's list, the candidate is not in
  the central one. Without an organisation nothing aggregates them.

## Break it on purpose
1. **A ghost in the catalog.** As yourself (project owner), register an agent that doesn't exist:
   ```bash
   gcloud agent-registry services create ghost-agent --project=$PLATFORM_PROJECT_ID --location=$REGION \
     --display-name="Ghost agent" --agent-spec-type=no-spec \
     --interfaces=url=https://$REGION-aiplatform.googleapis.com/v1/projects/$TEAM_A_PROJECT_ID/locations/$REGION/reasoningEngines/1:streamQuery,protocolBinding=http-json
   gcloud agent-registry agents list --project=$PLATFORM_PROJECT_ID --location=$REGION
   ```
   Predict: accepted? Listed next to the real one? Does the next Terraform plan notice it? (Expected:
   yes, yes, no: Terraform only knows the entries it created.) Three lessons: the registry checks
   nothing; whoever holds editor (owners too) decides what the catalog says; and drift outside
   Terraform is invisible to it. Clean up:
   `gcloud agent-registry services delete ghost-agent --project=$PLATFORM_PROJECT_ID --location=$REGION`
2. **A stale entry (thought exercise; don't do it to prod).** Team-a renames the agent, or deletes
   and recreates it: new ID. What does the catalog say, and who finds out first? (The entry still
   points at the dead ID until someone changes `catalog.tf`; the first caller finds out.) Fixes:
   automatic registration across projects (needs an org), or the release pipeline updates the entry
   after each deploy.
3. **Who sees what (thought exercise).** Viewer is granted on the whole platform project, so once
   team-b registers an agent, `sa-deploy-team-a` sees it too. Is that right for a catalog? What must
   never go into a description?

## Clean up
Nothing to stop: catalog entries cost nothing and run nothing. `end-of-day.sh` as usual.

## Interview sound-bite
"The registry is the platform's catalog: which agents, tools and endpoints exist, who owns them,
where to call them. Agent Runtime agents register themselves in their own project; a central view
across projects needs a management boundary on a folder or organisation. Without one, the platform
keeps the central catalog as code: entries are PRs, only the pipeline can write, tenants can read.
A catalog is not access control and not a health check: being listed doesn't let you call
anything, and a manual entry goes stale unless the release pipeline maintains it. Models don't go
in the registry: the gateway decides which model runs."

## Gotchas
- **`gcloud agent-registry` missing or old** in Cloud Shell: `gcloud components update`. Some
  features are Preview (`gcloud alpha agent-registry`); 6a only uses GA commands.
- **Provider version**: `google_agent_registry_service` needs the Google provider **7.39+**. The stack
  pins `>= 7.39, < 8.0`; the other stacks keep their older floor.
- **No versioning** in the registry: an entry is the current description, not a history. Git
  (`catalog.tf`) is the history.
- **Private URL in a public-looking catalog**: `llm.platform.internal` only resolves inside the
  platform's DNS. That's correct: the catalog says where, the network decides who.
- **Google-hosted MCP servers** are registered in `global` only; our entries are regional
  (`us-central1`). A query in the wrong location returns nothing, not an error.
