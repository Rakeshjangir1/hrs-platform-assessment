# CI/CD pipeline metrics

Pipeline data comes from two places:

1. **GitHub Actions** - an OpenTelemetry export step at the end of each workflow sends the run as a trace (one span per job and step) to the gateway, with these attributes:
   - `tenant` (team name), `cicd.pipeline.name`, `cicd.pipeline.result`, `vcs.repository.name`, `vcs.ref.head.name`

```yaml
  export-telemetry:
    needs: [test, build-push, update-gitops]
    if: always()
    runs-on: ubuntu-latest
    steps:
      - uses: corentinmusard/otel-cicd-action@v1
        with:
          otlpEndpoint: https://otlp.eu01.nr-data.net
          otlpHeaders: api-key=${{ secrets.NEW_RELIC_LICENSE_KEY }}
          otelServiceName: ci-${{ env.TEAM }}
          githubToken: ${{ secrets.GITHUB_TOKEN }}
          extraAttributes: tenant=${{ env.TEAM }}
```

2. **Argo CD** - Argo CD already exposes Prometheus metrics (sync status, sync duration, health). A `prometheus` receiver on the gateway scrapes them. Each Argo CD Application has label `tenant`.

From this we get per team:
- deployment frequency
- pipeline duration (p50 / p95)
- pipeline failure rate
- lead time from commit to running in prod
- rollbacks and failed syncs
