# SERVICE : Cloud Monitoring (dashboard, alert policies)
# LAYER   : Operations — "is the platform healthy right now, and is anyone burning tokens?"
# WHY     : One dashboard for the platform team: gateway traffic, guardrail blocks, tokens per
#           team, model latency, and the agents' own request metrics.
#           Two alerts, each tied to a decision someone has to make:
#             gateway errors -> something is broken (the backend, Model Armor, a key)
#             token burn     -> one app is spending far above normal (a loop, a leak, abuse)
#           Notification channels are NOT in code: they hold people's email addresses. Add your
#           own channel to the policies in the console (runbook 8a, step 5).

locals {
  metric_prefix = "logging.googleapis.com/user"
  # The same metric under its PromQL name: dots -> underscores, the first slash -> a colon.
  # A log-based metric can exist on many resource types, so PromQL must be told which one: "global",
  # the ResourceType set in the proxy policy ML-UsageLog. Without it the alert is rejected (400).
  promql_tokens_sum = "logging_googleapis_com:user_llm_gateway_tokens_sum{monitored_resource=\"global\"}"
}

resource "google_monitoring_dashboard" "platform" {
  project = var.platform_project_id
  dashboard_json = jsonencode({
    displayName = "Agent platform — gateway and agents"
    mosaicLayout = {
      columns = 12
      tiles = [
        {
          xPos = 0, yPos = 0, width = 6, height = 4
          widget = {
            title = "Gateway requests by status"
            xyChart = {
              dataSets = [{
                plotType = "STACKED_BAR"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"${local.metric_prefix}/llm_gateway_requests\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_SUM"
                      crossSeriesReducer = "REDUCE_SUM"
                      groupByFields      = ["metric.label.status"]
                    }
                  }
                }
              }]
            }
          }
        },
        {
          xPos = 6, yPos = 0, width = 6, height = 4
          widget = {
            title = "Guardrail blocks (prompt = before the model, response = after)"
            xyChart = {
              dataSets = [
                {
                  plotType       = "STACKED_BAR"
                  legendTemplate = "prompt blocked"
                  timeSeriesQuery = {
                    timeSeriesFilter = {
                      filter = "metric.type=\"${local.metric_prefix}/llm_gateway_requests\" AND metric.label.prompt_verdict=\"MATCH_FOUND\""
                      aggregation = {
                        alignmentPeriod    = "300s"
                        perSeriesAligner   = "ALIGN_SUM"
                        crossSeriesReducer = "REDUCE_SUM"
                      }
                    }
                  }
                },
                {
                  plotType       = "STACKED_BAR"
                  legendTemplate = "response blocked"
                  timeSeriesQuery = {
                    timeSeriesFilter = {
                      filter = "metric.type=\"${local.metric_prefix}/llm_gateway_requests\" AND metric.label.response_verdict=\"MATCH_FOUND\""
                      aggregation = {
                        alignmentPeriod    = "300s"
                        perSeriesAligner   = "ALIGN_SUM"
                        crossSeriesReducer = "REDUCE_SUM"
                      }
                    }
                  }
                }
              ]
            }
          }
        },
        {
          xPos = 0, yPos = 4, width = 6, height = 4
          widget = {
            title = "Tokens per app (sum per 5 min)"
            xyChart = {
              dataSets = [{
                plotType = "LINE"
                # A distribution metric holds a count, a sum and buckets. PromQL reads its _sum:
                # the total tokens, not the average or a percentile.
                timeSeriesQuery = {
                  prometheusQuery = "sum by (app) (increase(${local.promql_tokens_sum}[5m]))"
                }
              }]
            }
          }
        },
        {
          xPos = 6, yPos = 4, width = 6, height = 4
          widget = {
            title = "Model latency p95 (ms), by app"
            xyChart = {
              dataSets = [{
                plotType = "LINE"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"${local.metric_prefix}/llm_gateway_model_latency\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_DELTA"
                      crossSeriesReducer = "REDUCE_PERCENTILE_95"
                      groupByFields      = ["metric.label.app"]
                    }
                  }
                }
              }]
            }
          }
        },
        {
          # Agent Runtime's built-in metrics live in TEAM-A's project. They show here only once
          # team-a is in this project's metrics scope (runbook 8a, step 4). Until then: "No data".
          xPos = 0, yPos = 8, width = 12, height = 4
          widget = {
            title = "Agent Runtime requests by agent and response code (team-a, via metrics scope)"
            xyChart = {
              dataSets = [{
                plotType = "STACKED_BAR"
                timeSeriesQuery = {
                  timeSeriesFilter = {
                    filter = "metric.type=\"aiplatform.googleapis.com/reasoning_engine/request_count\" AND resource.type=\"aiplatform.googleapis.com/ReasoningEngine\""
                    aggregation = {
                      alignmentPeriod    = "300s"
                      perSeriesAligner   = "ALIGN_SUM"
                      crossSeriesReducer = "REDUCE_SUM"
                      groupByFields      = ["resource.label.reasoning_engine_id", "metric.label.response_code"]
                    }
                  }
                }
              }]
            }
          }
        }
      ]
    }
  })

  depends_on = [google_logging_metric.gateway_requests, google_logging_metric.gateway_tokens,
  google_logging_metric.gateway_model_latency]
}

# ---- Alerts ----------------------------------------------------------------------------------
resource "google_monitoring_alert_policy" "gateway_errors" {
  project      = var.platform_project_id
  display_name = "LLM gateway: server errors"
  combiner     = "OR"

  conditions {
    display_name = "5xx responses from the gateway"
    condition_threshold {
      # resource.type is mandatory in an alert filter (the API rejects it otherwise, a plan cannot see
      # that). It must match ResourceType in the proxy policy ML-UsageLog.
      filter          = "metric.type=\"${local.metric_prefix}/llm_gateway_requests\" AND resource.type=\"global\" AND metric.label.status=monitoring.regex.full_match(\"5.*\")"
      comparison      = "COMPARISON_GT"
      threshold_value = 0
      duration        = "0s"
      aggregations {
        alignment_period     = "300s"
        per_series_aligner   = "ALIGN_SUM"
        cross_series_reducer = "REDUCE_SUM"
      }
      trigger {
        count = 1
      }
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = <<-EOT
      The gateway returned 5xx: the model backend failed or timed out (502/504), or Model Armor
      was unreachable (503, fail closed). Look up the requests in BigQuery
      (`llm_usage.llm_gateway_usage`, filter jsonPayload.status) or in Logs Explorer
      (log `llm-gateway-usage`). Runbook: docs/phases/phase-8-observability-cost.md.
    EOT
  }

  alert_strategy {
    auto_close = "1800s"
  }

  depends_on = [google_logging_metric.gateway_requests]
}

resource "google_monitoring_alert_policy" "token_burn" {
  project      = var.platform_project_id
  display_name = "LLM gateway: token burn per app"
  combiner     = "OR"

  conditions {
    display_name = "One app used more than 200k tokens in an hour"
    # A threshold on a DISTRIBUTION needs a number: PromQL sums the tokens (_sum) per app.
    condition_prometheus_query_language {
      query               = "sum by (app) (increase(${local.promql_tokens_sum}[1h])) > 200000"
      duration            = "0s"
      evaluation_interval = "300s"
    }
  }

  documentation {
    mime_type = "text/markdown"
    content   = <<-EOT
      One app passed 200k tokens in an hour. Our agents use ~1-3k per question, so this is ~100
      questions an hour: a loop, a leaked key or abuse. Find the app in the alert's labels; the
      gateway quota caps REQUESTS, not tokens. To stop it now: revoke or rotate that app's key
      (apigee-onboard-team.sh). Runbook: docs/phases/phase-8-observability-cost.md.
    EOT
  }

  depends_on = [google_logging_metric.gateway_tokens]
}
