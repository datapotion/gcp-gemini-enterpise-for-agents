# Agent Platform Accelerator (GCP POC)

A reusable GenAI/agent **platform** on Google Cloud: landing zone, IAM, networking,
LLM gateway (Apigee), guardrails (Model Armor), agent runtimes (Agent Runtime / Cloud Run / GKE),
registry, RAG (grounding on team documents), evaluation, monitoring, cost governance and CI/CD — all in Terraform.
Agents are deliberately simple; the platform is the point.

**Working model:** code lives here → GitHub → run in Cloud Shell. After Phase 0, Cloud Build runs Terraform.

| Phase | Topic | Status |
|---|---|---|
| 0 | Bootstrap: projects, state bucket, CI identity, budget | **done** — [runbook](docs/phases/phase-0-bootstrap.md) |
| 0b | Cloud Build pipeline (plan on PR, apply on merge) | **done** — [runbook](docs/phases/phase-0b-cloud-build.md) |
| 1 | IAM per team | **done** — [runbook](docs/phases/phase-1-iam.md) |
| 2 | Networking | **done** — [runbook](docs/phases/phase-2-network.md) |
| 3 | Data perimeter: egress lockdown (enforced) + VPC-SC (designed — ADR-006) | **done** — [runbook](docs/phases/phase-3-vpc-sc.md) |
| 4 | Apigee LLM gateway + Model Armor | **done** (optional: rev 3 with built-in AI policies) — [runbook](docs/phases/phase-4-gateway.md) |
| 5 | Runtimes: 5a Cloud Run; 5b Agent Runtime (Agent Platform managed hosting + sessions + memory); 5c GKE (+ Gemma as a 2nd gateway model), theory only; comparison ADR-012 | **done** (5.0 OpenAI-compatible gateway ✔, 5a Cloud Run ✔, 5b Agent Runtime + memory ✔, 5c GKE theory ✔, ADR-012 ✔) — [runbook](docs/phases/phase-5-runtimes.md) |
| 6 | Registries: models, agents, tools (native Agent Platform registry if available at the time; else Apigee API hub or own catalog, recorded in an ADR) | **6a done** (Agent Registry: central catalog as code, local auto-registration verified; ADR-014) — [runbook](docs/phases/phase-6-registry.md) |
| 6b | RAG / knowledge layer, build vs buy: (1) managed search first (Google's managed search / RAG Engine) as the baseline; (2) own build on BigQuery vector search: event-triggered ingestion (new/changed/deleted docs), embeddings via the gateway, per-document permission filtering, inside the perimeter, Model Armor on retrieved text; ADR records the decision (connectors, Document AI parsing, hybrid search + reranking noted, not built) | |
| 7 | Evaluation gate in CI, using the Agent Platform evaluation service: 7a golden dataset + live ground truth + LLM judge, run by hand; 7b candidate agent → eval → promote in Cloud Build | **done** (7a ✔ gate green; 7b ✔ PR gate + approved release) — [runbook](docs/phases/phase-7-evaluation.md) |
| 8 | Monitoring (agent tracing from ADK + Agent Runtime in Cloud Trace) + cost optimization | **8a done, 8b partly** (traces, gateway usage log, dashboard, token report and tenant budget verified; alerts deployed but not fire-tested; billing reports and chargeback wait for billing data; ADR-015) — [runbook](docs/phases/phase-8-observability-cost.md) |
| 9 | Gemini Enterprise rollout (the employee app, distinct from the Agent Platform): publish our agents to it | |
| 10 | Packaging + consulting artefacts | |

**Agent Platform features deliberately out of scope:** Model Garden endpoints (always-on GPU cost; Gemma on GKE in 5c, described not built, tells the 2nd-model story) and tuning (cost; the talking point is "RAG for knowledge, prompts for behaviour, tuning only for style or format at scale").

Interview notes, phase by phase: [docs/interview-notes.md](docs/interview-notes.md).

Every file starts with a `SERVICE / LAYER / WHY` header. Terms: [docs/glossary.md](docs/glossary.md). Decisions: [docs/adr/](docs/adr/).
