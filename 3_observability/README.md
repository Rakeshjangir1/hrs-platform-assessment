# Observability (OpenTelemetry + New Relic)

## How data flows

```
App pods (OTel SDK / auto-instrumentation)
        |  OTLP 4317/4318
        v
OTel Collector AGENT (DaemonSet, every node)
  - kubelet + host metrics, container logs, app traces
  - adds k8s metadata + "tenant" label from the namespace
        |
        v
OTel Collector GATEWAY (Deployment, 2-6 replicas with HPA)
  - drops noise (health checks, debug logs)
  - tail sampling: keep all errors and slow traces, 20% of the rest
  - single place for the New Relic license key
        |  OTLP/HTTP + gzip
        v
New Relic EU (otlp.eu01.nr-data.net)
  - dashboards, SLOs, alerts (alerts as code in newrelic/alerts.tf)
```

## Files

| File | What it is |
|---|---|
| `otel/collector-agent-values.yaml` | Helm values for the agent DaemonSet |
| `otel/collector-gateway-values.yaml` | Helm values for the gateway, New Relic exporter, sampling, filtering |
| `otel/ci-pipeline-metrics.md` | How GitHub Actions and Argo CD data is collected |
| `newrelic/dashboard-platform.json` | Dashboard (SLOs, resources, CI/CD) with a team filter. Import in New Relic: Dashboards > Import |
| `newrelic/alerts.tf` | Alert policy per team: error budget burn, latency, CPU near quota |

## Install

```bash
kubectl create namespace observability
kubectl -n observability create secret generic newrelic-license --from-literal=key=<NEW_RELIC_LICENSE_KEY>

helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm install otel-gateway open-telemetry/opentelemetry-collector -n observability -f otel/collector-gateway-values.yaml
helm install otel-agent   open-telemetry/opentelemetry-collector -n observability -f otel/collector-agent-values.yaml

cd newrelic && export TF_VAR_newrelic_api_key=<USER_API_KEY> && terraform init && terraform apply -var newrelic_account_id=<ID>
```

Apps send data to `otel-agent` on the node (or use the OpenTelemetry Operator for auto-instrumentation).

## Tenant isolation in monitoring data

- Every team namespace has the label `tenant=<team>`. The agent copies it onto **every** metric, log and trace.
- Data without a tenant (platform components) gets `tenant=platform`.
- Dashboards and alerts always filter by `tenant`.
- Access: each team gets a New Relic group with access to its own dashboards and alert policy. For strict separation, high-sensitivity teams can get their own New Relic sub-account, routed by the gateway using the `routing` connector on the `tenant` attribute.

## SLIs and SLOs

| SLI | How measured | SLO |
|---|---|---|
| Availability | % of server spans without error | 99.9% per 30 days |
| Latency | p95 of server span duration | < 500 ms |
| Deployment success | % of Argo CD syncs that end Healthy | > 95% |
| Pipeline duration | p95 of GitHub Actions run time | < 15 min |
| Platform API | EKS API server availability | 99.95% |

Error budget for 99.9% = about 43 minutes per month per team. Alerts fire on fast burn (error rate above 1% for 5 min) so teams act before the budget is gone.

## Key platform KPIs

- **Deployment frequency** and **lead time** per team (DORA)
- **Change failure rate** and **time to restore** per team (DORA)
- **CPU / memory used vs quota** per team (capacity planning and cost)
- **Node utilisation** (right sizing, spot usage)
- **Pod restarts and OOM kills** per team
- **Telemetry volume per team** (keeps New Relic cost under control)
