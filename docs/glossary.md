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
