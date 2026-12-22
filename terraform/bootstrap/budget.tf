# SERVICE : Cloud Billing — Budgets
# LAYER   : Cost governance
# WHY     : Emails you at 50% / 90% / 100% of the monthly amount for these two
#           projects. A budget ALERTS; it does not cap spending. (Capping needs a
#           Pub/Sub + Cloud Function that disables billing — a later talking point.)

resource "google_billing_budget" "poc" {
  billing_account = var.billing_account_id
  display_name    = "agent-platform-poc"

  budget_filter {
    # Budgets want project NUMBERS, formatted as projects/123456.
    projects = [
      "projects/${data.google_project.platform.number}",
      "projects/${google_project.team_a.number}",
    ]
  }

  amount {
    specified_amount {
      # currency_code omitted on purpose: it must match the billing account's
      # currency, and leaving it out means "use the account's currency".
      units = tostring(var.budget_amount)
    }
  }

  threshold_rules { threshold_percent = 0.5 }
  threshold_rules { threshold_percent = 0.9 }
  threshold_rules { threshold_percent = 1.0 }
  # Emails go to Billing Account Admins (you) by default.
}

# Phase 8 (ADR-015): a budget PER TENANT. The account-wide budget above says "the POC costs too
# much"; this one says WHICH TEAM is spending. Team-a's own project carries what bypasses the
# gateway: Agent Runtime compute, Memory Bank, the eval judge. Gateway model calls are billed to
# the PLATFORM project and split per team from the gateway's token log (runbook 8b).
# Still alerts only. Capping (a function that disables billing on the project) shuts everything
# down and can lose data: a talking point, deliberately not built.
resource "google_billing_budget" "team_a" {
  billing_account = var.billing_account_id
  display_name    = "tenant-team-a"

  budget_filter {
    projects = ["projects/${google_project.team_a.number}"]
  }

  amount {
    specified_amount {
      units = tostring(var.team_a_budget_amount)
    }
  }

  threshold_rules { threshold_percent = 0.5 }
  threshold_rules { threshold_percent = 1.0 }
  # Forecast: alert when the month is PROJECTED to pass the budget, before it actually does.
  threshold_rules {
    threshold_percent = 1.0
    spend_basis       = "FORECASTED_SPEND"
  }
}
