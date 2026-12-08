# Phase 1 — IAM per team (identity, least privilege, data isolation)

## What you are building, in plain words
Each tenant team's agent gets **its own identity** (a service account) with **only** the access it
needs: run BigQuery jobs in its own project, read its own dataset, write telemetry. Nothing else.
Then you **prove** the isolation by acting as that identity and getting `403` on someone else's data.

| You create | GCP service | Data-engineering analogy |
|---|---|---|
| `sa-agent-team-a` | IAM service account | The SA one team's DAGs run as |
| Custom role `agentTelemetryWriter` (3 permissions) | IAM custom roles | A DB role with exactly the grants a job needs |
| `team_a_sales.orders_by_status` view + dataset grant | BigQuery + dataset IAM | Dataset-level access per domain team |
| `platform_finance.revenue_by_month` (no tenant access) | BigQuery | Finance's restricted dataset |
| `modules/tenant` | Terraform module | A reusable onboarding template |

**Three IAM ideas you'll use in every interview answer**
1. **Who / what / where:** a *binding* = member (who) + role (what) + resource (where). Same role on a
   dataset vs on a project = very different blast radius.
2. **Impersonation, not keys:** humans test as a service account by getting a 1-hour token
   (`roles/iam.serviceAccountTokenCreator` on that SA). No key files to leak.
3. **BigQuery splits permissions:** *run a job* (project, `jobUser`) vs *read data* (dataset, `dataViewer`).

New files: `terraform/modules/tenant/*`, `terraform/stacks/10-tenants/*`, `scripts/bq-as.sh`.
Changed: `terraform/bootstrap/ci_service_account.tf`, `terraform/bootstrap/cicd.tf`.

## Steps

**1. Get the branch** (Cloud Shell)
```bash
cd ~/gcp-gemini-enterpise-for-agents && git fetch && git checkout phase-1-iam && git pull
```

**2. Give the pipeline its Phase 1 permissions — by hand, in bootstrap**
```bash
cd terraform/bootstrap
terraform plan    # expect: 3 to add (CI roles), 2 to change (triggers also watch terraform/modules/**)
terraform apply
```
Why not through the pipeline? The pipeline must not be the one that decides to raise its own
permissions. (It technically *could* — it holds projectIamAdmin. That's the escalation risk from Phase 0.)

**3. Ship the stack through the pipeline**
- GitHub → open a PR `phase-1-iam` → `master`.
- Plan build: `05-platform-services` → *No changes*; `10-tenants` → **`Plan: 14 to add`**.
  Read it: 1 service account, 1 custom role, 2 datasets, 2 views, 3 IAM bindings, 5 APIs.
- Merge → Cloud Build History → **Approve** → wait for success.
```bash
git checkout master && git pull
```

**4. Allow yourself to act as the agent (temporarily)**
```bash
SA=sa-agent-team-a@agentplat-team-a-ab838.iam.gserviceaccount.com
gcloud iam service-accounts add-iam-policy-binding "$SA" --project=agentplat-team-a-ab838 \
  --member="user:$(gcloud config get-value account)" --role="roles/iam.serviceAccountTokenCreator"
```
IAM changes can take 1–2 minutes to apply. If step 5 says permission denied right away, wait and retry.

## Proof — 4 tests, predict each result BEFORE running it
```bash
cd ~/gcp-gemini-enterpise-for-agents
```
**A. Own data, own project** → expect rows
```bash
bash scripts/bq-as.sh "$SA" agentplat-team-a-ab838 \
  'SELECT * FROM `agentplat-team-a-ab838.team_a_sales.orders_by_status`'
```
**B. Someone else's data** → expect `403` *Access Denied … platform_finance*
```bash
bash scripts/bq-as.sh "$SA" agentplat-team-a-ab838 \
  'SELECT * FROM `agentplat-platform-ab838.platform_finance.revenue_by_month` LIMIT 5'
```
**C. Run a job in someone else's project** → expect `403` … `bigquery.jobs.create`
```bash
bash scripts/bq-as.sh "$SA" agentplat-platform-ab838 'SELECT 1'
```
**D. Take your impersonation right away, run A again** → expect a gcloud error, no token at all
```bash
gcloud iam service-accounts remove-iam-policy-binding "$SA" --project=agentplat-team-a-ab838 \
  --member="user:$(gcloud config get-value account)" --role="roles/iam.serviceAccountTokenCreator"
```
Then re-run test A. (Removal can also take a minute to apply — if A still works, wait and retry.)

B and C fail for **different** reasons — make sure you can say which permission is missing in each.

## Break it on purpose: the shortcut grant Terraform can't see
1. Give back TokenCreator (step 4). Then do what a rushed engineer does — grant at **project** level:
   ```bash
   gcloud projects add-iam-policy-binding agentplat-platform-ab838 \
     --member="serviceAccount:$SA" --role="roles/bigquery.dataViewer" --condition=None
   ```
2. Re-run test **B** → now it **works**. One line opened *every* dataset in the platform project.
3. Does Terraform notice? Run a read-only plan of the stack yourself:
   ```bash
   cd terraform/stacks/10-tenants
   terraform init -backend-config="bucket=agentplat-platform-ab838-tfstate" -backend-config="prefix=stacks/10-tenants"
   TF_VAR_platform_project_id=agentplat-platform-ab838 TF_VAR_team_a_project_id=agentplat-team-a-ab838 \
   TF_VAR_region=us-central1 terraform plan
   ```
   Result: **No changes.** `google_project_iam_member` is *non-authoritative*: it manages only its own
   binding and ignores everything else. Don't `apply` from here — applying is the pipeline's job.
4. Clean up:
   ```bash
   gcloud projects remove-iam-policy-binding agentplat-platform-ab838 \
     --member="serviceAccount:$SA" --role="roles/bigquery.dataViewer" --condition=None
   gcloud iam service-accounts remove-iam-policy-binding "$SA" --project=agentplat-team-a-ab838 \
     --member="user:$(gcloud config get-value account)" --role="roles/iam.serviceAccountTokenCreator"
   rm -rf .terraform .terraform.lock.hcl
   ```
*Lesson:* drift detection has blind spots. Fixes: authoritative resources (`google_project_iam_binding`
/ `_policy`, with care), IAM Recommender, Policy Analyzer, and alerts on `SetIamPolicy` audit logs (Phase 8).

## Interview sound-bite
"Each tenant's agent runs as its own service account, created by a reusable Terraform tenant module.
It gets a custom role with just the three telemetry permissions, `jobUser` on its own project and
`dataViewer` on its own dataset only. Nobody holds keys: engineers test by short-lived impersonation,
granted temporarily. I proved isolation with 403s on another team's dataset and project. I also
showed that a project-level shortcut grant is invisible to non-authoritative Terraform IAM, which is
why we also alert on IAM changes in audit logs."

## Gotchas
- Custom roles are soft-deleted for 7+ days: recreating the same `role_id` fails — undelete instead.
- BigQuery dataset location must match the source: public `thelook_ecommerce` is in `US`.
- Without an org we can't enforce "no service account keys" (org policy). In a client org: enforce
  `iam.disableServiceAccountKeyCreation` (see ADR-001).
