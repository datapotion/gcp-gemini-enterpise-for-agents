# Phase 0b — Cloud Build pipeline (Terraform runs from git, not from your hands)

## What you are building, in plain words
Until now YOU ran `terraform apply`. In a real platform nobody does that by hand: a change is
proposed in a pull request (PR), a machine shows what it would change (plan), a human reviews,
and after merge a machine applies it — as a service account, with a log of everything.

```
 you: branch + commit ──► GitHub PR ──► Cloud Build trigger 1: PLAN  (read-only, log to review)
                                │
                           merge to master
                                ▼
                         Cloud Build trigger 2: waits for APPROVE ──► APPLY (as sa-cloudbuild-terraform)
```

| You create | GCP service | Data-engineering analogy |
|---|---|---|
| GitHub **connection** (manual, browser login) | Cloud Build 2nd-gen repositories | Connecting Airflow/Composer to your git repo |
| Repository link + 2 **triggers** (bootstrap Terraform) | Cloud Build | CI job that runs dbt tests on PR, deploys on merge |
| `cloudbuild/*.yaml` | Cloud Build config | The CI pipeline definition (like a GitHub Actions workflow) |
| `terraform/stacks/05-platform-services` | Service Usage | First "real" change shipped through the pipeline |

New files: `terraform/bootstrap/cicd.tf`, `cloudbuild/terraform-plan.yaml`, `cloudbuild/terraform-apply.yaml`,
`terraform/stacks/05-platform-services/*`.

## Steps (Cloud Shell)

**1. Get the code**
```bash
cd ~/gcp-gemini-enterpise-for-agents && git checkout master && git pull
```

**2. Let Cloud Build's own robot store the GitHub token** (it keeps it in Secret Manager)
```bash
gcloud projects add-iam-policy-binding agentplat-platform-ab838 \
  --member="serviceAccount:service-817984016@gcp-sa-cloudbuild.iam.gserviceaccount.com" \
  --role="roles/secretmanager.admin" --condition=None
```
`service-<NUMBER>@gcp-sa-cloudbuild...` is a **service agent**: an identity Google creates for
a service to act inside your project. Different from *our* `sa-cloudbuild-terraform`.

**3. Create the GitHub connection** (the one step Terraform can't do: it needs your browser)
```bash
gcloud builds connections create github github --region=us-central1
```
Open the URL it prints → authorize "Google Cloud Build" on GitHub → **install the app on
`gcp-gemini-enterpise-for-agents` only** (not "All repositories" — least privilege again).
```bash
gcloud builds connections describe github --region=us-central1 --format="value(installationState.stage)"
```
Must print `COMPLETE`. If it prints an action/URL, open it and finish the install.

**4. Add the triggers with bootstrap Terraform** (still you, one last time)
```bash
cd terraform/bootstrap
cat >> terraform.tfvars <<'EOF'
github_repo_uri        = "https://github.com/datapotion/gcp-gemini-enterpise-for-agents.git"
github_connection_name = "github"
EOF
terraform plan     # expect: 3 to add (repository link + 2 triggers), 0 change, 0 destroy
terraform apply
```

**5. Ship your first change through the pipeline**
```bash
cd ~/gcp-gemini-enterpise-for-agents
git checkout -b feat/enable-cloud-trace
nano terraform/stacks/05-platform-services/main.tf
#   add a line under artifactregistry:   "cloudtrace.googleapis.com", # tracing (Phase 8)
git commit -am "Enable Cloud Trace API in platform project"
git push -u origin feat/enable-cloud-trace
```
- On GitHub: open a **Pull request** to `master`. A check from Cloud Build appears on the PR.
- Console → Cloud Build → **History** (region us-central1): open the build, read the log.
  Expect `STACK: 05-platform-services` and `Plan: 2 to add`.
- **Merge** the PR. A new build appears in History as **Awaiting approval** → open → **Approve**.
  (Approve greyed out? Grant yourself `roles/cloudbuild.builds.approver` on the platform project.)
- When it finishes:
```bash
gcloud services list --enabled --project=agentplat-platform-ab838 | grep -E "artifactregistry|cloudtrace"
git checkout master && git pull
```

## Proof
- Both APIs enabled — and **you never ran terraform for them**.
- `gcloud storage ls gs://agentplat-platform-ab838-tfstate/stacks/05-platform-services/` shows a state file.
- Cloud Build History shows the plan build (PR) and the apply build (merge) with who approved it.

## Break it on purpose
1. **"Plan passed" does not mean "allowed".** In a new branch, add to `05-platform-services/main.tf`:
   ```hcl
   resource "google_storage_bucket" "test" {
     name     = "${var.platform_project_id}-ci-test"
     location = var.region
   }
   ```
   PR → plan **succeeds** (it only *describes* the change). Merge → approve → apply **fails with 403**:
   the CI service account was never given `storage.buckets.create`. Then revert with another PR
   (`git revert`), don't "fix" it by granting more roles.
   *Lesson: least privilege is enforced at apply time; plan can't catch missing permissions.*
2. **Change outside included_files.** Edit only `README.md` in a PR → no build runs. *Lesson: why trigger filters exist.*

## Interview sound-bite
"Infrastructure changes go through PRs: Cloud Build plans on every PR, and after merge an apply
build waits for manual approval, then runs as a dedicated least-privilege service account.
PR builds from outside contributors need an owner's /gcbrun comment, because otherwise a fork
could run arbitrary code with our CI identity. State is split per stack with a partial backend
config, so one stack's destroy can never touch another's state."
