# Interview notes — the platform, phase by phase

How to use this: learn the **60-second pitch**, then one **"Say"** per phase. Keep the **story** for
"tell me about a problem you hit", and the **"If they push"** answers for follow-ups. **"Be honest"**
marks what was not built or not proven: say it before they find it.

## The 60-second pitch
"I built an agent platform on Google Cloud, not just an agent. The agent itself is deliberately
simple: it answers questions about a team's orders. The platform around it is the point.

Each team gets its own project, identity and private network. Every agent reaches its model through one
Apigee gateway, which checks the key, applies a quota, screens the prompt and the answer with Model
Armor, and counts tokens per team. Agents run on Agent Runtime, with Cloud Run as the alternative; I
built both and compared them. A change to an agent can't reach production until a candidate version has passed an
evaluation gate and a human has approved the release. Traces, dashboards and budgets show what's
happening and what it costs. Everything is Terraform, delivered through pull requests.

I built it in a personal account with no organisation, so I can tell you exactly which controls are
enforced and which are designed but need an organisation."

## The path of one request (draw this)
```
user ─▶ agent (Agent Runtime, own identity)
          │  1. private network, API key from Secret Manager
          ▼
        Apigee gateway ─▶ key? quota? ─▶ Model Armor (prompt) ─▶ Gemini ─▶ Model Armor (answer)
          │                                                                     │
          │  one usage line per call: app, tokens, verdicts                      ▼
          ▼                                                             agent ─▶ tool ─▶ BigQuery
        BigQuery + dashboard + alerts                                   (own dataset only)
```
One question usually means **two** model calls: the first picks the tool, the second writes the answer.

---

## Phase 0 — Bootstrap: the landing zone
**Say:** "I set up the projects, the Terraform state bucket, the budget and the pipeline's identity by
hand once, because a pipeline can't create itself. After that, platform changes go through Terraform.
The pipeline has its own service account with only the roles each phase needs, never owner or editor."

- **Why it matters to a client:** you can say who can change the platform, and prove it.
- **If they push, "what's the riskiest role?"** Project IAM admin: whoever has it can grant
  themselves anything. Only the pipeline holds it, and a human adds new pipeline roles.
- **Be honest:** no organisation, so no folders and no enforced org policies (ADR-001).

## Phase 0b — CI/CD for infrastructure
**Say:** "Every infrastructure change is a pull request. Cloud Build shows the plan on the PR; after
merge, the apply waits for a manual approval. Each stack has its own state, so destroying one can't
touch another."

- **Story:** "A green plan isn't proof. One of my alert policies planned fine and failed on apply,
  because Google only checks the query when it creates the alert. I fixed it with a second PR, not by
  hand in the console."
- **If they push, "what about forks?"** An outsider's PR needs an owner's `/gcbrun` comment before it
  builds. Otherwise a fork could run its own code with our pipeline's identity.

## Phase 1 — IAM per team
**Say:** "Each team is one Terraform module: its own service account, a small custom role for telemetry,
the right to run BigQuery jobs in its own project, and read access to its own dataset only. There are no
service account keys; people test through short-lived impersonation."

- **Proof:** the same identity reads its own data, and gets a 403 on another team's data.
- **If they push, "why are job and data access separate?"** In BigQuery one permission decides who
  pays for the query, the other who can read the data. You often want to grant only one.
- **If they push, "does Terraform catch a manual grant?"** Not an *extra* one, with the usual IAM
  resources. So you also need alerts on IAM changes in the audit logs.

## Phase 2 — Networking
**Say:** "Nothing has a public IP. Workloads reach Google APIs over Private Google Access. Engineers
connect through IAP, which checks IAM first, so SSH is never open to the internet. The IP ranges are
planned up front so they never overlap, including room for GKE."

- **If they push, "why peering and not Shared VPC?"** Shared VPC needs an organisation. For a client
  I'd use it: one host project owned by the network team, with the teams as service projects. Peering is
  non-transitive, so teams can't reach each other through the platform.
- **Cost habit:** Cloud NAT is billed by the hour, so it was created per session and removed at the
  end of the day.

## Phase 3 — Data perimeter
**Say:** "IAM decides who can read data. It can't stop someone who is allowed to read it from copying it
somewhere else. So I use two layers: the network blocks everything except Google's restricted API
address, and VPC Service Controls decides which projects those APIs can move data between."

- **Story:** "I tested the network layer alone and found its blind spot: it can't tell our storage
  bucket from an attacker's, because both are the same Google API. That's the case for VPC Service
  Controls."
- **If they push, "how would you roll it out?"** Dry-run first, read the violation logs, add the
  exceptions that are legitimate, then enforce.
- **Be honest:** the network layer is enforced. The VPC-SC perimeter is written and planned, not
  applied, because it needs an organisation.

## Phase 4 — LLM gateway and guardrails
**Say:** "Agents never get permission to call Gemini. They get an API key to an Apigee gateway, and the
gateway calls Gemini as itself. So there is one place for keys, quotas, model choice, safety checks and
token counting. Model Armor checks the prompt on the way in and the answer on the way out. If Model
Armor is down, the request is refused, not waved through."

- **Story:** "The model I planned to use was retired before the phase first ran. Because the gateway
  picks the model, moving to the new one was one line of configuration and no client change."
- **If they push, "why Apigee and not a small proxy on Cloud Run?"** Products, keys, quotas,
  developer onboarding and analytics come built in. A small proxy is fine for one team; it becomes a
  product you maintain once many teams use it.
- **If they push, "fail closed hurts availability?"** Yes, and that's a decision for the client. For
  customer or regulated data I'd fail closed.
- **Be honest:** I wrote the Model Armor calls by hand to learn them. In production I'd evaluate
  Apigee's built-in Model Armor and token quota policies. Our quota counts requests, not tokens.

## Phase 5.0 — An OpenAI-compatible gateway
**Say:** "I gave the gateway an OpenAI-compatible API. Any framework can use it by changing a URL and a
key, and we can add other model providers behind it without touching the agents."

- **Story:** "At first a blocked answer returned a 502. Client libraries retry server errors, so one
  blocked question took 43 seconds, probably regenerating the answer each time. I changed it to a 400,
  which isn't retried, and the logs then showed one call. The status code is part of the design."
- **Trade-off to mention:** checking the whole answer means no streaming. The options are refuse
  streaming (mine), hold the answer back and then release it, or check it in chunks.

## Phase 5a — Agent on Cloud Run
**Say:** "Each agent has its own service account and its own gateway key in Secret Manager, readable
only by that agent. All its traffic goes through the team's private network. The platform team owns
networks, identities and guardrails; each team deploys its own agent with an identity that can't change
any of those."

- **If they push, "what's easy to miss?"** The default network setting only sends private addresses
  through your VPC. Everything else skips your firewall. Set it to all traffic, and with an
  organisation, enforce that by policy.
- **Limit:** conversation history was in memory, so it's lost on restart and can't be shared between
  instances.

## Phase 5b — Agent on Agent Runtime
**Say:** "I deployed the same agent to Google's managed runtime. Conversations are stored for you, and
Memory Bank remembers facts about a user between conversations. It runs in Google's project, so I
connected it to our private gateway with a Private Service Connect interface."

- **Proof:** I told it "I only care about returned orders". A brand-new conversation already knew that.
- **If they push, "PSC endpoint or PSC interface?"** Opposite directions. With an endpoint, we reach
  into a Google service. With an interface, a Google service reaches into our network.
- **If they push, "least privilege?"** The documented deploy role could also call models directly, around
  the gateway. I replaced it with a custom role that can only manage agents.
- **Cost trap:** the default keeps one instance always running. I set the minimum to zero.

## Phase 5c — GKE, and choosing a runtime
**Say:** "I choose a runtime with questions, not preferences. Users who come back to a conversation:
Agent Runtime. A stateless API or job: Cloud Run. An existing Kubernetes platform, or your own models on
GPUs: GKE. Whatever the choice, model calls still go through the gateway, so the guardrails don't change."

- **Be honest:** I ran Agent Runtime and Cloud Run. GKE I designed but didn't build: it adds a
  cluster fee and possibly GPUs, and wouldn't have changed the decision.

## Phase 6 — Agent registry
**Say:** "The registry is the catalogue: which agents exist, who runs them and where to call them. Agents
on Agent Runtime register themselves in their own project. The central catalogue is code: a new entry is
a pull request, and only the pipeline can write to it."

- **Finding:** the automatic entries also record which identity runs each agent. That's governance
  data you'd otherwise maintain by hand.
- **If they push, "does being listed give access?"** No. The catalogue says where, IAM decides who. It
  isn't a health check either: a manual entry can go stale.
- **If they push, "where are the models?"** Not in this registry. The gateway decides which model runs.
- **Be honest:** collecting every project's agents automatically needs a folder or organisation. I
  left out agent-to-agent (A2A): the wrapper would have replaced the app our evaluation gate and memory
  depend on.

## Phase 6b — RAG (designed, not built)
**Say:** "I didn't build RAG in this POC, but I did work out the options and their idle cost. I'd start
with managed search as a baseline, and build our own only if it falls short on permissions, data
location or quality."

- **Options:** managed search is fastest to start. BigQuery vector search costs almost nothing when
  idle and suits teams whose data is already there. Cloud SQL with pgvector suits an app that already
  uses Postgres. RAG Engine's default storage bills even when idle, so check that first.
- **What makes RAG hard:** not the vector search. It's keeping documents current, including deletions;
  showing each user only what they may read; and treating retrieved text as untrusted input.
- **Data-engineering angle:** ingestion is a pipeline with change capture, data quality checks and
  access rules. That's familiar ground for you.

## Phase 7 — Evaluation gate
**Say:** "Every agent ships with a set of test questions and pass marks, in the same repo. Facts are
checked in code against live data. Tone, scope and quality are scored by an LLM judge. A third set of
questions tries to break it, and nothing unsafe may get through. A pull request deploys a candidate
version, tests that, and only a passing change is released, after approval."

- **Story:** "I told the agent never to use its tools and to estimate instead. It answered confidently
  with invented numbers: 15 returned orders, when the real figure was 12,629. The gate failed it on
  facts, tool use and the judge's score, and production never saw it."
- **Second story:** "A better prompt once failed the gate. The agent began refusing a bad question by
  itself, while my test expected the *gateway* to block it. I changed the test to check the outcome,
  not which layer did the work."
- **If they push, "can you trust an LLM judge?"** Not alone. Anything that can be checked in code is.
  The judge's model and prompt are pinned, and it's gated on an average with some margin. In production
  I'd use a different model from the agent's and calibrate it against human scores.
- **Be honest:** nine test questions is a POC. A repo admin can still bypass the check. And the release
  step doesn't itself verify that this exact commit passed.

## Phase 8 — Observability and cost
**Say:** "Three sources, three questions. Traces explain why one request was slow. The gateway's usage
log says which team used how many tokens. The billing export says what it cost. To charge teams back, I
split the model bill by each team's share of tokens."

- **Story:** "One trace took 5.6 seconds: 74% was the model and 12% was the database query. Tuning the
  query would have been wasted effort. The fix is fewer or faster model calls."
- **Design points:** count tokens *before* the safety check, because an answer you block has still been
  paid for. Keep prompts out of traces until someone decides who may read them.
- **Data-engineering story:** "The billing data was in the US multi-region and our usage log in one
  region, and BigQuery can't join across the two. I moved one total between the queries, not the tables."
- **If they push, "is all model use counted?"** No. The evaluation judge and Memory Bank call models
  outside the gateway. Their cost lands on the team's own project, so I built a report to show it.
- **Be honest:** traces, metering, the dashboard and the token report ran end to end. The cost reports
  (services, spend outside the gateway, chargeback) are built but haven't run on real billing data yet.
  The token alert is deployed but I haven't made it fire.

---

## Questions that cut across phases
**"What would you change for a real client?"** Start from an organisation: folders, org policies, Shared
VPC, enforced VPC Service Controls. Then token quotas, a real certificate on the gateway, a larger test
set, and separate repos for the platform and each team.

**"Who owns what?"** The platform team owns the road: network, identities, gateway, guardrails and the
minimum quality bar. Each team owns its agent, its test data and its release decision.

**"How do you control cost?"** Scale to zero, remove hourly resources daily, a quota per app, a budget per
team, and tokens counted per team. Budgets only warn: a hard stop means switching off billing, which can
take everything down.

**"How do you stop prompt injection?"** In layers, because no single check is enough: Model Armor on the
prompt and the answer, a narrow instruction, tools that can only read one dataset, no internet access,
and attack questions in the evaluation gate. If an injection gets through, there's little it can reach.

**"What was the hardest part?"** "Identity across projects. Cloud Build refused to run a trigger as a
service account from another project, whatever roles I gave it, because that needs an organisation. I
stopped adding roles, gave the pipeline an identity in its own project and let it impersonate the
team's deployer. It works, and I think it's a cleaner design." Then mention that you removed the extra roles.

## Numbers worth remembering
| Number | What it is |
|---|---|
| 2 | Model calls for one simple question |
| 5.6 s, 74% | One traced question, and the model's share of it |
| 896 in / 265 out | Tokens for that question |
| 43 s | One blocked answer, before 502 became 400 |
| 15 vs 12,629 | Invented vs real returned orders in the failed evaluation |
| 0.2 / 0.44 / 2.57 | Facts, tool use and judge score (out of 5) in that failed run |
