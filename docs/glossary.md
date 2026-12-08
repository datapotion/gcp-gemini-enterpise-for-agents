# Glossary — grows every phase

Old names still appear in code and APIs (`vertexai`, `aiplatform.googleapis.com`).

| Term | Plain meaning | Data-engineering analogy |
|---|---|---|
| **Gemini Enterprise Agent Platform** | Google's developer platform for models + agents. **Was Vertex AI** (renamed Apr 2026) | BigQuery-level "the engine room" |
| **Gemini Enterprise** (app) | Chat app where employees use agents. Was Agentspace | Looker — where business users consume |
| **Agent Runtime** | Managed hosting for agents. Was Agent Engine | Dataflow (managed) vs your own Spark |
| **ADK** | Python framework to write agents | Your pipeline code (Beam/dbt) |
| **Apigee** | API gateway — the front desk every call passes (auth, quotas, logs) | — |
| **LLM gateway** | Apigee used in front of model calls: per-team token quotas, routing, guardrails | — |
| **Model Armor** | Guardrails: scans prompts/answers for injection, sensitive data, harm | Data quality checks, on text |
| **VPC Service Controls** | Fence stopping data leaving a set of projects, even with valid creds | — |
| **IAM** | Who can do what on which resource | Dataset/table permissions |
| **Service account** | Non-human identity a program runs as | The SA your Airflow DAG uses |
| **Terraform state** | Terraform's record of what it created | Airflow metadata DB |
| **Landing zone** | The base layout: projects, IAM, network, policies | Your data platform's base setup |
| **Quota project** | Project charged for API usage when you call as a user | — |
| **Drift** | Real cloud state differs from the code (someone clicked in the console). `plan` shows it | Table schema changed outside your migrations |
| **API dependency** | Some APIs need others (Cloud Build needs Logging). `--force` disables dependents too | Upstream/downstream DAG tasks |
| **Cloud Build trigger** | Rule: "when X happens in git, run this build config" | Airflow sensor + DAG run |
| **Build config** (`cloudbuild/*.yaml`) | The steps a build runs, each in a container | A CI workflow file |
| **Service agent** | Google-owned identity a service uses inside your project (`service-<num>@gcp-sa-…`) | — |
| **Partial backend config** | `backend "gcs" {}` left empty; bucket/prefix passed at `init` | Parameterised connection string |
| **Stack** | One Terraform folder with its own state and lifecycle | One deployable dbt project |
