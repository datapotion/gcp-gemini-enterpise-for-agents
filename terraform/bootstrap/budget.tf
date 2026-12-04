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
