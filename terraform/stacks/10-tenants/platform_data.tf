# SERVICE : BigQuery (platform project)
# LAYER   : Security / governance
# WHY     : "Someone else's data" for the isolation test. Team A's agent has
#           NO grant here, so querying it must fail with 403 Access Denied.

resource "google_project_service" "platform_bigquery" {
  project            = var.platform_project_id
  service            = "bigquery.googleapis.com"
  disable_on_destroy = false
}

resource "google_bigquery_dataset" "platform_finance" {
  project                    = var.platform_project_id
  dataset_id                 = "platform_finance"
  friendly_name              = "Platform finance (restricted)"
  description                = "Restricted. No tenant has access."
  location                   = "US"
  delete_contents_on_destroy = true # POC only
  labels                     = { env = "poc", managed-by = "terraform", team = "platform" }

  depends_on = [google_project_service.platform_bigquery]
}

resource "google_bigquery_table" "revenue_by_month" {
  project             = var.platform_project_id
  dataset_id          = google_bigquery_dataset.platform_finance.dataset_id
  table_id            = "revenue_by_month"
  deletion_protection = false # POC only

  view {
    use_legacy_sql = false
    query          = <<-SQL
      SELECT FORMAT_DATE('%Y-%m', DATE(created_at)) AS month,
             ROUND(SUM(sale_price), 2)               AS revenue
      FROM `bigquery-public-data.thelook_ecommerce.order_items`
      GROUP BY month
    SQL
  }
}
