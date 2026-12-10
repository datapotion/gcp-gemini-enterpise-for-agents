# SERVICE : Apigee (organization, instance, environment, environment group)
# LAYER   : Gateway
# WHY     : The managed front door for all model traffic.
#
#   organization  = your Apigee "account" (one per project). EVALUATION = free ~60 days.
#   instance      = the running gateway servers in one region (the slow part: 30-90 min)
#   environment   = a deployment stage for proxies ("eval")
#   envgroup      = the hostname(s) clients call; routes to environments
#
# NETWORKING: "disable_vpc_peering = true" → no VPC peering / IP range reservation.
# Clients reach the instance through Private Service Connect (psc.tf): a private IP
# inside THEIR VPC that leads to the gateway. Only projects in consumer_accept_list may connect.

resource "google_apigee_organization" "org" {
  project_id          = var.platform_project_id
  analytics_region    = var.region
  runtime_type        = "CLOUD"
  billing_type        = "EVALUATION"
  disable_vpc_peering = true

  depends_on = [google_project_service.gateway]
}

resource "google_apigee_instance" "main" {
  name     = "usc1"
  location = var.region
  org_id   = google_apigee_organization.org.id

  consumer_accept_list = [var.platform_project_id, var.team_a_project_id]

  timeouts {
    create = "120m"
    delete = "120m"
  }
}

resource "google_apigee_environment" "eval" {
  name   = "eval"
  org_id = google_apigee_organization.org.id
}

resource "google_apigee_instance_attachment" "eval" {
  instance_id = google_apigee_instance.main.id
  environment = google_apigee_environment.eval.name
}

resource "google_apigee_envgroup" "llm" {
  name      = "llm"
  org_id    = google_apigee_organization.org.id
  hostnames = ["llm.platform.internal"] # clients send this as the Host header
}

resource "google_apigee_envgroup_attachment" "llm" {
  envgroup_id = google_apigee_envgroup.llm.id
  environment = google_apigee_environment.eval.name
}

output "apigee_service_attachment" {
  value = google_apigee_instance.main.service_attachment
}
