# Phase 2 — Networking (private by default)

## What you are building, in plain words
A **VPC** is your private network inside GCP. Workloads that run on *your* infrastructure (VMs, GKE
in Phase 5, Apigee's connection in Phase 4) need one. The platform rule: **no public IPs**. Then:
- How do private workloads call Google APIs (BigQuery, Gemini)? → **Private Google Access**
- How do they reach the internet (pip install)? → **Cloud NAT** (outbound only; billed hourly → per session)
- How do engineers SSH in without public IPs? → **IAP** (identity-checked tunnel)
- How do platform and team-a networks talk? → **VPC peering**

```
                 Google APIs (*.googleapis.com)            Internet
                        ▲  Private Google Access              ▲  Cloud NAT (per session)
                        │                                     │
 ┌── vpc-platform 10.10.0.0/20 ──┐  peering  ┌── vpc-team-a 10.20.0.0/20 ─────────────┐
 │  (Apigee connection, Phase 4) │◄─────────►│  VMs / GKE nodes; pods 10.21.0.0/17     │
 └───────────────────────────────┘           │  SSH only via IAP (35.235.240.0/20)     │
                                             └──────────────────────────────────────────┘
```

| You create | GCP service | Data-engineering analogy |
|---|---|---|
| `vpc-platform`, `vpc-team-a` + subnets (`modules/network`) | VPC | The private network your Dataproc/Composer runs in |
| Firewall rules | VPC firewall | Security groups / allowed IPs on a DB |
| Peering platform ↔ team-a | VPC Network Peering | Private link between two VPCs |
| `nat-team-a` (session) | Cloud NAT | NAT gateway so private Dataproc nodes can pip install |

New: `modules/network/*`, `stacks/20-network/*`, `sessions/nat-team-a/*`, `config/poc.env`,
`scripts/session.sh`, `scripts/end-of-day.sh`. Changed: `bootstrap/ci_service_account.tf`.

## Steps

**1. Get the branch + bootstrap (you, by hand)**
```bash
cd ~/gcp-gemini-enterpise-for-agents && git fetch && git checkout phase-2-network && git pull
cd terraform/bootstrap
terraform plan    # expect: 4 to add (networkAdmin + securityAdmin on both projects), 0 change, 0 destroy
terraform apply
```

**2. PR → plan → merge → approve**
- `10-tenants`, `05-platform-services`: *No changes*. `20-network`: **`Plan: 13 to add`**
  (4 APIs, 2 VPCs, 2 subnets, 3 firewall rules, 2 peerings).
- Merge → approve → success, then `git checkout master && git pull`.

**3. Check for the "default" network** — enabling the Compute API usually creates one, with firewall
rules that allow SSH/RDP **from the whole internet**:
```bash
for p in agentplat-platform-ab838 agentplat-team-a-ab838; do
  echo "== $p"; gcloud compute networks list --project=$p --format="table(name,x_gcloud_subnet_mode)"
done
```
**Optional.** Nothing in this platform uses it. If `default` is listed and you want it gone, delete it
(rules first, then the network). If you keep it, always pass `--subnet` when creating VMs here:
```bash
P=<project-id>
gcloud compute firewall-rules list --project=$P --filter="network~/default$" --format="value(name)" \
  | xargs -r -n1 gcloud compute firewall-rules delete --project=$P --quiet
gcloud compute networks delete default --project=$P --quiet
```
In a client org, the org policy `compute.skipDefaultNetworkCreation` prevents this. We have no org → manual.

## Proof — a private VM

**4. Create a VM with no public IP and no identity** (e2-micro in us-central1: free-tier machine; the disk costs a few cents/month — delete it after)
```bash
gcloud compute instances create test-vm --project=agentplat-team-a-ab838 --zone=us-central1-a \
  --machine-type=e2-micro --subnet=snet-team-a-us-central1 --no-address --tags=iap-ssh \
  --no-service-account --no-scopes --image-family=debian-12 --image-project=debian-cloud
gcloud compute ssh test-vm --project=agentplat-team-a-ab838 --zone=us-central1-a --tunnel-through-iap
```
(First SSH creates a key and may take a minute. If asked for a passphrase, Enter is fine.)

**5. Inside the VM — predict each result first**
```bash
curl -s -o /dev/null -w "google apis: %{http_code}\n" https://www.googleapis.com/discovery/v1/apis
curl -s -m 8 -o /dev/null -w "internet: %{http_code}\n" https://example.com || echo "internet: BLOCKED"
exit
```
Expected: `google apis: 200` (Private Google Access) and `internet: BLOCKED` (no NAT).

**6. Turn on NAT for this session, test again, turn it off**
```bash
bash scripts/session.sh up nat-team-a          # review the plan (2 to add), type yes
gcloud compute ssh test-vm --project=agentplat-team-a-ab838 --zone=us-central1-a --tunnel-through-iap \
  --command='curl -s -m 8 -o /dev/null -w "internet: %{http_code}\n" https://example.com'
bash scripts/session.sh down nat-team-a
```
Now `internet: 200`. NAT is outbound-only: nothing on the internet can start a connection to the VM.

**7. Peering is up**
```bash
gcloud compute networks peerings list --project=agentplat-platform-ab838
```
`STATE: ACTIVE`.

**8. Clean up the VM**
```bash
gcloud compute instances delete test-vm --project=agentplat-team-a-ab838 --zone=us-central1-a --quiet
bash scripts/end-of-day.sh      # destroys sessions, then lists anything still running
```

## Break it on purpose: drift on a setting (compare with Phase 1)
1. Recreate the VM (step 4). Turn off Private Google Access the "quick" way:
   ```bash
   gcloud compute networks subnets update snet-team-a-us-central1 --region=us-central1 \
     --project=agentplat-team-a-ab838 --no-enable-private-ip-google-access
   ```
2. Re-run the google-apis `curl` from step 5 → it now **times out**. (Wait a minute if it doesn't yet.)
   This is the classic "BigQuery client hangs on a private VM" incident.
3. Does Terraform notice this time? Read-only plan:
   ```bash
   cd terraform/stacks/20-network
   terraform init -backend-config="bucket=agentplat-platform-ab838-tfstate" -backend-config="prefix=stacks/20-network"
   TF_VAR_platform_project_id=agentplat-platform-ab838 TF_VAR_team_a_project_id=agentplat-team-a-ab838 \
   TF_VAR_region=us-central1 terraform plan
   ```
   **Yes:** `1 to change` — `private_ip_google_access: false -> true`. A resource attribute Terraform
   owns is detected; an *extra* IAM grant (Phase 1) was not. Know the difference.
4. Repair, clean up:
   ```bash
   gcloud compute networks subnets update snet-team-a-us-central1 --region=us-central1 \
     --project=agentplat-team-a-ab838 --enable-private-ip-google-access
   rm -rf .terraform .terraform.lock.hcl && cd ~/gcp-gemini-enterpise-for-agents
   gcloud compute instances delete test-vm --project=agentplat-team-a-ab838 --zone=us-central1-a --quiet
   ```

## Interview sound-bite
"Workloads have no public IPs. They reach Google APIs through Private Google Access and the
internet only through Cloud NAT, outbound-only. Engineers SSH via IAP, which checks IAM before
opening a tunnel, so port 22 is never open to the internet. I keep a non-overlapping IP plan
including GKE pod and service ranges, because overlaps block peering and hybrid connectivity
later. In a client org this would be a Shared VPC in a host project with tenant service projects;
my POC had no org, so I used per-project VPCs with peering — which is non-transitive, so tenants
can't reach each other through the platform."

## Gotchas
- Default network + default compute service account (which gets **Editor** on the project) appear
  when the Compute API is enabled. Org policies prevent both in a client org.
- Peering is **non-transitive** and needs non-overlapping ranges.
- Cloud NAT costs per hour per gateway + per GB processed → per-session stack.
