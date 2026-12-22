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
| **IAM binding** | member (who) + role (what) + resource (where) | GRANT role ON object TO user |
| **Custom role** | Your own role: a hand-picked list of permissions | A DB role with exact grants |
| **Impersonation** | Getting a short-lived token to act as a service account, instead of a key file | `SET ROLE` / sudo, time-limited |
| **Service account key** | A long-lived JSON credential file for an SA. Leak risk — avoid | A password in a config file |
| **Non-authoritative IAM** (`_iam_member`) | Terraform manages only its own grant; ignores others | — |
| **Authoritative IAM** (`_iam_binding`/`_policy`) | Terraform owns *all* grants for a role/resource; removes others | Full `REVOKE ALL` then re-grant |
| **Terraform module** | Reusable folder of Terraform called with inputs | A dbt macro / package |
| **VPC** | Your private network in GCP (global), with regional subnets | The network Dataproc/Composer runs in |
| **Subnet / CIDR** | An IP range in one region, e.g. 10.20.0.0/20 = 4,096 addresses | — |
| **Secondary range** | Extra IP range on a subnet, used by GKE for pods and services | — |
| **Firewall rule** | Allow/deny traffic by source, port, target tag. Implied: deny ingress, allow egress | DB allow-list |
| **Private Google Access** | Private-IP-only workloads can call `*.googleapis.com` | — |
| **Cloud NAT** | Outbound-only internet for private workloads (billed hourly) | NAT gateway for pip install |
| **IAP TCP forwarding** | SSH through Google after an IAM check; no public IP, no open port 22 | Bastion host, but managed |
| **VPC peering** | Private link between two VPCs. Non-transitive | — |
| **Shared VPC** | One VPC in a host project used by many service projects. Needs an org | — |
| **Session stack** | Terraform in `terraform/sessions/`, created/destroyed per practice day | — |
| **Exfiltration** | Data leaving where it's allowed to be, often by an authorised identity | Someone exporting a table to a personal bucket |
| **VPC Service Controls (VPC-SC)** | Fence around projects: for listed Google APIs, data can't cross the fence unless a rule allows it | — |
| **Service perimeter** | One such fence: projects + restricted services + rules | — |
| **Dry-run perimeter** | Logs what *would* be blocked, blocks nothing. Always first | Running a new DQ rule in warn-only mode |
| **Ingress / egress rule** | Exception letting a specific identity/API cross into / out of the perimeter | — |
| **Access level** | Condition on the caller (IP range, device) used in perimeter rules | — |
| **restricted.googleapis.com** | Google API VIP serving only VPC-SC-supported APIs (199.36.153.4/30) | — |
| **private.googleapis.com** | Google API VIP serving most APIs (199.36.153.8/30) | — |
| **Private DNS zone** | DNS answers visible only inside chosen VPCs | — |
| **Apigee** | Managed API gateway: every call passes its checks (key, quota, safety) before the backend | Governed data-access layer |
| **LLM gateway** | Apigee (or similar) in front of model APIs: per-team keys, token limits, guardrails, routing | — |
| **Northbound / southbound** | Client → gateway / gateway → backend | — |
| **Apigee org / instance / environment / envgroup** | Account / running servers in a region / deployment stage / hostname that routes to environments | — |
| **API proxy, policy, flow** | Front-door config / one step / ordered list of steps | — |
| **API product** | A *plan*: which APIs, environments, quota, custom attributes | A data access tier |
| **Developer / app / API key** | The consumer team / its application / the credential the app sends | Subscriber / client / token |
| **Model Armor** | Google service that scans prompts and responses (injection, jailbreak, harm, sensitive data, bad URLs) | DQ rules on text |
| **Fail closed** | If the safety check can't run, block — don't let the request through unchecked | — |
| **Private Service Connect (PSC)** | A private IP in YOUR VPC that leads to one service in another project | Private endpoint |
| **Proxy revision** | Each import creates a new numbered version; deploy one, roll back to another | Versioned deployment |
| **Built-in AI policies (Apigee)** | SanitizeUserPrompt / SanitizeModelResponse (Model Armor), PromptTokenLimit, LLMTokenQuota: LLM-gateway features as config, no code | — |
| **PostClientFlow** | Apigee flow that runs after the response is sent, whatever the outcome; used for logging and billing records | Audit write after commit |
| **Thinking tokens** | Tokens a reasoning model spends before answering; billed as output, often far more than the visible answer | Hidden intermediate spill |
| **OpenAI-compatible API** | The Chat Completions request/response shape (`messages`, `choices`, `usage`) that most LLM tools speak; many providers offer it | A common SQL dialect |
| **LiteLLM** | Open-source library that calls 100+ model providers through one interface; ADK uses it via `LiteLlm` | A JDBC driver |
| **Bearer token** | `Authorization: Bearer <secret>` header: whoever holds the secret is let in | Connection-string password |
| **Streaming (SSE)** | The answer arrives token by token instead of all at once | Micro-batches vs one batch |
| **Direct VPC egress** | Cloud Run sends its outbound traffic into your VPC subnet; `all-traffic` = everything, `private-ranges-only` = only 10.x etc. | Routing all job traffic via the corporate proxy |
| **Service agent (Cloud Run)** | Google-managed identity of the Cloud Run service itself (pulls images); not your app's identity | The scheduler's account vs the job's account |
| **Secret Manager** | Stores secrets as versions; access granted per secret; Cloud Run can inject one as an env var | Vault for connection strings |
| **Artifact Registry** | Stores container images (and packages) | Artifact repository for job JARs |
| **Cold start** | Delay when a scaled-to-zero service gets its first request and must start an instance | Cluster spin-up before the first job |
| **Platform / tenant boundary** | Platform owns networks, identities, guardrails; tenants own their code, runtimes and table contents, deployed by their own identity | Platform team owns the warehouse; domain teams own their schemas |
| **actAs (iam.serviceAccountUser)** | Permission to make a resource RUN AS a service account; needed to deploy Cloud Run as agt-x | Permission to schedule a job under a service user |
| **Org policy** | Organisation-wide rules Google enforces on every request, e.g. allowed Cloud Run egress; needs an organisation | Database-level constraints nobody can bypass |
| **jobUser vs dataViewer** | Run queries (project) vs read tables (dataset) | Warehouse usage vs table SELECT |
| **Reasoning engine** | The API name of an Agent Runtime agent (`projects/…/reasoningEngines/<id>`); old name, still in the API | Job ID in a managed service |
| **AdkApp** | Wrapper that turns an ADK agent into something Agent Runtime can serve (query, stream, sessions) | The entrypoint class a managed runner calls |
| **Source-files deploy** | Upload the code; Agent Runtime builds the image and imports the module remotely | Submitting a job's code, not a built JAR |
| **PSC interface (PSC-I)** | A Google-managed service (here Agent Runtime) gets a network interface INSIDE your VPC. Opposite direction of a PSC endpoint | A vendor's job given a NIC in your network |
| **Network attachment** | The VPC resource that offers a subnet to PSC interfaces, with an accept list of who may plug in | A reserved, approved port in your network |
| **DNS peering** | Lets a network in another project resolve names from YOUR private DNS zone | Sharing your internal DNS with a partner |
| **Managed sessions** | Conversation history stored by Agent Runtime, shared by all instances, kept across restarts | State in a metastore instead of executor memory |
| **min_instances** | Instances kept running with no traffic. Agent Runtime defaults to 1 (billed when idle); 0 = scale to zero | A cluster that never auto-terminates |
| **Memory Bank** | Agent Runtime's long-term memory: facts about a user, extracted from conversations by a Gemini model, searchable in later sessions | A user-profile table filled by an extraction job |
| **Session vs memory** | Session = one conversation's history; memory = facts kept across conversations | Transaction log vs a customer dimension |
| **GKE Autopilot** | GKE mode where Google runs the nodes and you pay per pod's requested CPU/memory; a cluster fee still applies | Serverless Spark vs managing executors |
| **Workload Identity Federation for GKE** | A Kubernetes service account acts as a Google IAM identity: no key files in pods | Each job runs as its own service account |
| **vLLM** | Open-source server for running models (e.g. Gemma) on GPUs, with an OpenAI-compatible API | A query engine you host yourself |
| **Endpoint attachment** (Apigee) | Lets Apigee reach a private backend in your VPC through a PSC service attachment | A private link from the gateway to your service |
| **Golden dataset** | Fixed test questions with the expected behaviour (tools, facts, refusal), kept in git with the agent | Data-quality test cases |
| **LLM judge** (autorater) | A model that scores another model's answer against written criteria | An automated reviewer with a checklist |
| **Trajectory** | The tools an agent called, in order, to reach its answer; scored by exact / in-order / any-order match, precision, recall | The lineage of a query result |
| **Release gate** | Thresholds an agent must meet before it is promoted; the eval's exit code stops the pipeline | A failing dbt test that blocks the deploy |
| **Adaptive rubric** | Evaluation-service metric where the judge writes pass/fail checks for each prompt, then grades against them; score = pass rate | Test cases generated per input |
| **Candidate agent** | A separate deployment of the changed agent (own name, identity and key), evaluated before anything reaches prod | A staging table loaded and tested before the swap |
| **Promotion / release** | Deploying the code that passed the gate to the prod agent, after a human approval | Swapping staging into production |
| **Attestation** | A signed record that a check passed for an exact commit; a release step can refuse to deploy without it | A data-quality certificate attached to a load |
| **Agent Registry** | Agent Platform's catalog of agents, MCP servers, tools, endpoints and skills: what exists, what it does, where to call it | Dataplex / a data catalog |
| **Management boundary** | A folder or organisation setting that lets one project's registry see the agents of every project under it | A catalog that crawls every database in the company |
| **Registry Service / Endpoint** | A Service is the writable registry entry; the registry shows it as a read-only Agent, MCP server or Endpoint (a non-agent API, like our gateway) | The table you load vs the view people query |
| **A2A / agent card** | Agent-to-Agent protocol; the agent card is a JSON self-description (skills, URL, auth) other agents read to decide whether to call it | A dataset's schema + README that a pipeline can read |
| **MCP server** | A server that offers tools to agents over the Model Context Protocol | A shared UDF library |
| **Agent Gateway** | Google's enforcement point for agent traffic: checks the registry and IAM, applies Model Armor before an agent reaches a tool or another agent | A firewall with an allow-list from the catalog |
| **Trace / span** | A trace follows one request; each step in it (agent, tool, model call) is a span with a start, an end and attributes | A query plan with stage timings |
| **OpenTelemetry (OTel)** | The open standard for traces, metrics and logs; ADK and Agent Runtime emit it, Cloud Trace stores it | A common log format every tool understands |
| **PostClientFlow** (Apigee) | The last proxy flow, after the response is sent; it runs even after an error, so logging there sees every request | A `finally` block |
| **Log sink** | A rule that copies matching log entries to BigQuery, Cloud Storage or Pub/Sub | A CDC stream into the warehouse |
| **Log-based metric** | A Cloud Monitoring metric computed from log entries: a counter, or a distribution of a number in the log | An aggregate table refreshed every minute |
| **Distribution metric** | A metric whose value is a histogram (count, sum, buckets) per interval: percentiles, or the sum via PromQL `_sum` | A pre-aggregated histogram column |
| **Showback / chargeback** | Showback reports what each team used; chargeback bills each team its share of the cost | Usage report vs internal invoice |
| **Billing export** | Cloud Billing's line-by-line costs written to BigQuery (console setup, data hours later) | The invoice as a fact table |
