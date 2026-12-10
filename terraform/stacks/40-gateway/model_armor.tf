# SERVICE : Model Armor (template)
# LAYER   : Guardrails
# WHY     : One set of safety rules for ALL tenants, applied by the gateway:
#             - prompt injection / jailbreak ("ignore previous instructions...")
#             - responsible-AI categories (hate, harassment, dangerous, sexual)
#             - malicious URLs
#             - sensitive data (basic SDP: credit cards, SSNs, ...)
#           The gateway calls it on every prompt (and, as your exercise, on every answer).

resource "google_model_armor_template" "default" {
  location    = var.region
  template_id = "llm-gateway-default"

  filter_config {
    pi_and_jailbreak_filter_settings {
      filter_enforcement = "ENABLED"
      confidence_level   = "MEDIUM_AND_ABOVE"
    }

    rai_settings {
      rai_filters {
        filter_type      = "DANGEROUS"
        confidence_level = "MEDIUM_AND_ABOVE"
      }
      rai_filters {
        filter_type      = "HARASSMENT"
        confidence_level = "MEDIUM_AND_ABOVE"
      }
      rai_filters {
        filter_type      = "HATE_SPEECH"
        confidence_level = "MEDIUM_AND_ABOVE"
      }
      rai_filters {
        filter_type      = "SEXUALLY_EXPLICIT"
        confidence_level = "MEDIUM_AND_ABOVE"
      }
    }

    malicious_uri_filter_settings {
      filter_enforcement = "ENABLED"
    }

    sdp_settings {
      basic_config {
        filter_enforcement = "ENABLED"
      }
    }
  }

  depends_on = [google_project_service.gateway]
}
