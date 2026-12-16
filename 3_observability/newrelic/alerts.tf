# New Relic alerts as code (SLO burn + platform health).
# Same teams map as the infrastructure, so every new team gets alerts automatically.

terraform {
  required_providers {
    newrelic = {
      source  = "newrelic/newrelic"
      version = "~> 3.45"
    }
  }
}

provider "newrelic" {
  region     = "EU"
  account_id = var.newrelic_account_id
  api_key    = var.newrelic_api_key
}

variable "newrelic_account_id" {
  type = number
}

variable "teams" {
  type    = list(string)
  default = ["payments", "search", "booking"]
}

resource "newrelic_alert_policy" "team" {
  for_each            = toset(var.teams)
  name                = "team-${each.key}"
  incident_preference = "PER_CONDITION"
}

# Fast error budget burn: more than 1% errors for 5 minutes (14x burn of a 99.9% SLO)
resource "newrelic_nrql_alert_condition" "error_rate" {
  for_each  = toset(var.teams)
  policy_id = newrelic_alert_policy.team[each.key].id
  name      = "${each.key} - high error rate (SLO burn)"
  type      = "static"

  nrql {
    query = "SELECT percentage(count(*), WHERE otel.status_code = 'ERROR') FROM Span WHERE span.kind = 'server' AND tenant = '${each.key}'"
  }

  critical {
    operator              = "above"
    threshold             = 1
    threshold_duration    = 300
    threshold_occurrences = "all"
  }

  aggregation_window = 60
}

# Latency SLO: p95 above 500 ms for 10 minutes
resource "newrelic_nrql_alert_condition" "latency" {
  for_each  = toset(var.teams)
  policy_id = newrelic_alert_policy.team[each.key].id
  name      = "${each.key} - p95 latency above 500ms"
  type      = "static"

  nrql {
    query = "SELECT percentile(duration.ms, 95) FROM Span WHERE span.kind = 'server' AND tenant = '${each.key}'"
  }

  critical {
    operator              = "above"
    threshold             = 500
    threshold_duration    = 600
    threshold_occurrences = "all"
  }

  aggregation_window = 60
}

# Team close to its CPU quota (needs scale up or quota change)
resource "newrelic_nrql_alert_condition" "quota" {
  for_each  = toset(var.teams)
  policy_id = newrelic_alert_policy.team[each.key].id
  name      = "${each.key} - CPU near quota"
  type      = "static"

  nrql {
    query = "SELECT sum(k8s.pod.cpu.usage) FROM Metric WHERE tenant = '${each.key}'"
  }

  warning {
    operator              = "above"
    threshold             = 30 # set to 80% of the team cpu_quota
    threshold_duration    = 900
    threshold_occurrences = "all"
  }

  aggregation_window = 300
}

variable "newrelic_api_key" {
  description = "New Relic User API key (pass with TF_VAR_newrelic_api_key, never commit it)"
  type        = string
  sensitive   = true
}
