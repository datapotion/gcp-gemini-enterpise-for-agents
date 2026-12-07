# Phase 0 — Bootstrap (the landing zone's first brick)

## What you are building, in plain words
Before any AI, a platform team sets up the "ground": projects, who-can-do-what,
where Terraform keeps its memory, and a cost alarm. Everything later is built on top.

| You create | GCP service | Data-engineering analogy |
|---|---|---|
| `platform` project (by hand) + `team-a` project (Terraform) | Resource Manager | Separate datasets/projects per domain team |
| Terraform state bucket | Cloud Storage | Your dbt/airflow metadata DB — the tool's memory |
| `sa-cloudbuild-terraform` service account + roles | IAM | The service account your Airflow DAGs run as |
| Budget alert | Cloud Billing | A cost alert on BigQuery slot spend |

Files: `scripts/00-seed.sh`, `terraform/bootstrap/*.tf`

## Steps (all in Cloud Shell: console.cloud.google.com → `>_` icon top-right)

**1. Get the code**
```bash
git clone https://github.com/<you>/<repo>.git && cd <repo>
```

**2. Seed the platform project (one-time, by hand)**
```bash
export PLATFORM_PROJECT_ID="agentplat-platform-<suffix>"
export BILLING_ACCOUNT_ID="$(gcloud billing accounts list --format='value(name.basename())' --limit=1)"
echo $BILLING_ACCOUNT_ID              # check it's the right account
bash scripts/00-seed.sh
```
Values come from environment variables so account details never get committed to git.

**3. Configure Terraform**
```bash
cd terraform/bootstrap
cp terraform.tfvars.example terraform.tfvars
nano terraform.tfvars                 # same platform id + billing id, pick a team-a id
```

**4. Plan, read, apply**
```bash
terraform init
terraform plan        # READ it: how many resources? which ones? (expect 19 to add)
terraform apply
```

**5. Move the state into the bucket**
```bash
terraform output -raw tf_state_bucket
cp backend.tf.example backend.tf
nano backend.tf                       # paste the bucket name
terraform init -migrate-state         # answer yes
rm terraform.tfstate terraform.tfstate.backup
terraform plan                        # must say "No changes" — proves the migration worked
```

## Proof — run these and understand the output
```bash
gcloud projects list                                              # both projects exist
gcloud services list --enabled --project=<team-a-id>              # only the APIs we chose
gcloud projects get-iam-policy <team-a-id> \
  --flatten="bindings[].members" --filter="bindings.members:sa-cloudbuild" \
  --format="table(bindings.role)"                                 # the 3 CI roles
gcloud storage ls gs://<platform-id>-tfstate/bootstrap/                  # default.tfstate is there
```
Billing → Budgets & alerts in the console: `agent-platform-poc` exists.

## Break it on purpose (this is the learning)
1. **API switched off.** `gcloud services disable cloudbuild.googleapis.com --project=<platform-id>`,
   then `terraform plan`. Terraform sees drift and wants to re-enable it. *Lesson: Terraform
   is the source of truth; console clicks get reverted.*
2. **Quota project.** Comment out `user_project_override` in `providers.tf` → `terraform plan`.
   Read the budgets error. Put it back. *Lesson: user logins vs service accounts and quota projects.*
3. **State protection.** Run `terraform plan -destroy` (a dry run — it deletes nothing) and
   read what it would remove. Then explain to yourself why `force_destroy = false` and
   bucket versioning exist, and what happens to a team if state is lost.

## Errors you may hit for real
| Error says | Meaning | Fix |
|---|---|---|
| `project ID already exists` / `409` | IDs are global across all GCP | Change the ID |
| `Cloud billing quota exceeded` | Personal billing accounts link ~5 projects | Unlink/delete old projects |
| `SERVICE_DISABLED` / `API ... has not been used` | API off in the quota project | Check seed script ran fully |
| `could not find default credentials` | Terraform has no login | `gcloud auth application-default login` |
| `Precondition check failed` on budget | Currency / billing permission | Leave `currency_code` out; you must be Billing Account Admin |

## Interview sound-bite
"I bootstrapped the landing zone with a one-time seed, then everything in Terraform with
remote state in a versioned, non-public GCS bucket. CI runs as a dedicated service account
with phase-scoped roles; projectIamAdmin is the sensitive one, so only the pipeline holds it.
In a real org, the projects sit under folders with org policies — my POC had no org, so I
documented that gap (ADR-001)."

## Teardown (end of whole project, not now)
`terraform destroy` in this folder, then `gcloud projects delete <platform-id>`.
