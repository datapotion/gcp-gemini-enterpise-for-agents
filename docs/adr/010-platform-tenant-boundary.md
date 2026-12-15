# ADR-010: Platform/tenant boundary — who owns what, and who deploys it

**Status:** Accepted — 2026-12-13

## Context
Until 5a every resource was created by the platform pipeline. Real tenant teams ship agents, prompts
and tables far more often than the platform changes, and must not wait for (or be able to change)
platform infrastructure. Without a stated boundary, either every agent release becomes a platform PR,
or tenants get broad rights "to unblock them", and the guardrails of Phases 1–4 stop meaning anything.

## Decision
Split by **ownership and rate of change**:

| Owner | Owns | Delivered by |
|---|---|---|
| **Platform team** | projects, VPCs, firewall, DNS, PSC, gateway, registry, agent identities (`agt-*`), gateway-key secrets, dataset **containers** (location, readers, labels), guardrails | this repo, Terraform pipeline (`sa-cloudbuild-terraform`), reviewed PRs |
| **Tenant team** | agent code and images, Cloud Run services, Agent Runtime agents, tables / views / models **inside** its dataset | the tenant's own pipeline, running as **`sa-deploy-<tenant>`** |

`sa-deploy-<tenant>` (from `modules/tenant/deployer.tf`) holds only:
- `roles/run.developer` on the tenant project (deploy and update services);
- `roles/iam.serviceAccountUser` on **each agent SA**, not the project (deploy *as* its agents only);
- `roles/bigquery.dataEditor` on the tenant **dataset** (its tables, not the dataset itself).
- `roles/artifactregistry.reader` on the platform's **`agents` repo** (stack `50-agent-delivery`):
  `gcloud run deploy` resolves the image tag to a digest with the **caller's** credentials. Found by the
  first deploy (`artifactregistry.repositories.downloadArtifacts` denied). Read only: no push.
- custom role **`agentRuntimeDeployer`** on the tenant project (5b, ADR-011):
  `aiplatform.reasoningEngines.create/get/list/update/delete`. Not `roles/aiplatform.user`, which also
  allows calling models directly, around the gateway.

It cannot change networks, firewall, DNS, IAM, service accounts, read secrets, or reach other
projects (runbook 5a, test F, checks this with `testIamPermissions`).

In the POC one repo holds both sides: `terraform/**` is the platform, `agents/<agent>/**` stands in for
the tenant repo, and you impersonate `sa-deploy-team-a` to play the tenant pipeline.

## Consequences
- Tenants release without platform involvement; the platform reviews only baseline changes.
- **IAM controls actions, not deploy flags**: the deploy identity can still deploy with
  `--vpc-egress=private-ranges-only` and bypass the egress lockdown. Closing it needs an organisation
  policy (`run.allowedVPCEgress`), not available in this org-less POC (ADR-001). Until then: detect it
  (audit logs of Cloud Run revisions, Phase 8 alerting).
- `orders_by_status` is still created by the platform's tenant module: a POC shortcut from Phase 1;
  under this boundary it belongs in the tenant repo.
- The minimal role set is not yet proven: a deploy refused for a missing permission adds the smallest
  role that holds it, recorded here.

## Alternatives considered
- **Platform pipeline deploys everything**: one pipeline, but every agent release is an
  infrastructure change and the platform team becomes a bottleneck.
- **Tenants get `editor` / `owner` on their project**: fast, but they can rewrite the firewall,
  grant themselves model access and disable the controls the platform exists to provide.
- **Separate repos vs one repo with `CODEOWNERS`**: both work. What matters is separate ownership,
  separate pipelines and separate deploy identities. Separate repos are the common default.
