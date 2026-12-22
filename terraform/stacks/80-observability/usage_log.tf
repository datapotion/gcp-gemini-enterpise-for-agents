# SERVICE : Cloud Logging (log sink, log-based metrics) + BigQuery
# LAYER   : Operations — the per-team token record (8b) and gateway metrics (8a)
# WHY     : The gateway is the one place every model call passes, so it is where usage is
#           counted. Each request leaves ONE log line (ML-UsageLog, in the proxy's PostClientFlow,
#           which runs even when the proxy returns an error):
#             app, model, status, prompt/response guardrail verdicts, prompt/completion/total
#             tokens, model latency
#           From that one line:
#             sink    -> BigQuery table: "tokens per team per day", chargeback, audits (SQL)
#             metrics -> Cloud Monitoring: dashboard and alerts, within a minute
#           Same data, two consumers: BigQuery for questions about the past, Monitoring for now.

# ---- BigQuery: the token log -------------------------------------------------------------------
resource "google_bigquery_dataset" "llm_usage" {
  project     = var.platform_project_id
  dataset_id  = "llm_usage"
  location    = var.region
  description = "Gateway usage log (one row per model request), written by a log sink. ADR-015."
  labels      = local.labels

  # Table names come from the log: llm_gateway_usage (partitioned by day).
  default_partition_expiration_ms = 400 * 24 * 60 * 60 * 1000 # ~13 months: a year to compare against
}

resource "google_logging_project_sink" "llm_usage_to_bigquery" {
  project     = var.platform_project_id
  name        = "llm-usage-to-bigquery"
  destination = "bigquery.googleapis.com/projects/${var.platform_project_id}/datasets/${google_bigquery_dataset.llm_usage.dataset_id}"
  filter      = "logName=\"${local.usage_log_name}\""

  # One table partitioned by day, instead of a new table per day (llm_gateway_usage_20261222...).
  bigquery_options {
    use_partitioned_tables = true
  }

  # The sink writes as its OWN Google-managed identity, which needs write access to the dataset.
  unique_writer_identity = true
}

resource "google_bigquery_dataset_iam_member" "sink_writes_usage" {
  project    = var.platform_project_id
  dataset_id = google_bigquery_dataset.llm_usage.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = google_logging_project_sink.llm_usage_to_bigquery.writer_identity
}

# ---- Log-based metrics: the same lines as numbers ---------------------------------------------
# Labels are cheap to add now and impossible to change later (a metric's labels are fixed at
# creation). Keep them LOW-cardinality: app, model, status. Never a user ID or a message ID.
resource "google_logging_metric" "gateway_requests" {
  project     = var.platform_project_id
  name        = "llm_gateway_requests"
  description = "Gateway requests, by calling app, HTTP status and guardrail verdicts."
  filter      = "logName=\"${local.usage_log_name}\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "INT64"
    labels {
      key = "app"
    }
    labels {
      key = "status"
    }
    labels {
      key         = "prompt_verdict"
      description = "MATCH_FOUND = blocked before the model; NO_MATCH_FOUND = passed"
    }
    labels {
      key         = "response_verdict"
      description = "MATCH_FOUND = model answer blocked; NOT_CHECKED = the model was never called"
    }
  }

  label_extractors = {
    app              = "EXTRACT(jsonPayload.app)"
    status           = "EXTRACT(jsonPayload.status)"
    prompt_verdict   = "EXTRACT(jsonPayload.prompt_verdict)"
    response_verdict = "EXTRACT(jsonPayload.response_verdict)"
  }
}

resource "google_logging_metric" "gateway_tokens" {
  project     = var.platform_project_id
  name        = "llm_gateway_tokens"
  description = "Tokens per gateway request (prompt + completion), by calling app and model."
  filter      = "logName=\"${local.usage_log_name}\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "DISTRIBUTION"
    unit        = "1"
    labels {
      key = "app"
    }
    labels {
      key = "model"
    }
  }

  value_extractor = "EXTRACT(jsonPayload.tokens_total)"
  label_extractors = {
    app   = "EXTRACT(jsonPayload.app)"
    model = "EXTRACT(jsonPayload.model)"
  }

  bucket_options {
    exponential_buckets {
      num_finite_buckets = 20
      growth_factor      = 2
      scale              = 1
    }
  }
}

resource "google_logging_metric" "gateway_model_latency" {
  project     = var.platform_project_id
  name        = "llm_gateway_model_latency"
  description = "Time the model took per request (Apigee -> Gemini -> Apigee), in ms, by app."
  filter      = "logName=\"${local.usage_log_name}\" AND jsonPayload.model_latency_ms!=\"0\""

  metric_descriptor {
    metric_kind = "DELTA"
    value_type  = "DISTRIBUTION"
    unit        = "ms"
    labels {
      key = "app"
    }
  }

  value_extractor = "EXTRACT(jsonPayload.model_latency_ms)"
  label_extractors = {
    app = "EXTRACT(jsonPayload.app)"
  }

  bucket_options {
    exponential_buckets {
      num_finite_buckets = 20
      growth_factor      = 1.6
      scale              = 100
    }
  }
}

# ---- Billing export: an empty dataset, filled by Google once YOU switch the export on ----------
# The export itself can't be set up with Terraform or an API: Billing -> Billing export ->
# BigQuery export, by a Billing Account Administrator (runbook 8b, step 1). Multi-region "US" on
# purpose: only multi-region datasets get the previous month backfilled.
resource "google_bigquery_dataset" "billing_export" {
  project     = var.platform_project_id
  dataset_id  = "billing_export"
  location    = "US"
  description = "Cloud Billing export (standard + detailed usage cost). Filled by Google. ADR-015."
  labels      = local.labels
}

output "usage_table" {
  value = "${var.platform_project_id}.${google_bigquery_dataset.llm_usage.dataset_id}.llm_gateway_usage"
}
