# SERVICE : Cloud DNS (private zone in team-a's VPC)
# LAYER   : Networking — tenant → gateway
# WHY     : Phase 4 reached the gateway with `curl --resolve llm.platform.internal:443:10.20.0.100`:
#           a hand-made DNS answer that only works in one curl command. Agents (Phase 5) use normal
#           libraries, so the name must resolve for real. A PRIVATE zone answers only inside the
#           networks listed below; from the internet, platform.internal doesn't exist.
#           Cloud Run with Direct VPC egress uses this VPC's DNS, so the agent finds the gateway too.

resource "google_dns_managed_zone" "platform_internal" {
  project     = var.team_a_project_id
  name        = "platform-internal"
  dns_name    = "platform.internal."
  description = "Private names for platform services, visible inside team-a's VPC only"
  visibility  = "private"

  private_visibility_config {
    networks {
      network_url = "projects/${var.team_a_project_id}/global/networks/vpc-team-a"
    }
  }
}

resource "google_dns_record_set" "llm_gateway" {
  project      = var.team_a_project_id
  managed_zone = google_dns_managed_zone.platform_internal.name
  name         = "llm.platform.internal."
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_address.apigee_psc.address]
}
