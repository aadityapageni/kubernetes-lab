# otel-shop Helm chart

Deploys the four-service OTel Shop application plus an OpenTelemetry Collector,
Jaeger, Prometheus `ServiceMonitor`, `PrometheusRule`, and a Grafana dashboard.

## Components

| Component | Description |
|---|---|
| `frontend`, `checkout`, `inventory`, `payment` | FastAPI services from one image, differentiated by `ROLE` |
| `otel-shop-otel-collector` | Receives OTLP/gRPC and OTLP/HTTP, exports traces to Jaeger |
| `jaeger` | Jaeger all-in-one with in-memory trace storage and UI |
| `ServiceMonitor/otel-shop-apps` | Scrapes `/metrics` from the four app Services |
| `PrometheusRule/otel-shop-alerts` | Error-rate, latency, and target-down alerts |
| `ConfigMap/otel-shop-dashboard` | Grafana dashboard auto-imported by the sidecar |

## Install

Prometheus Operator CRDs must exist first:

```bash
helm upgrade --install monitoring \
  oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace \
  --version 92.17.1 \
  -f ../../labs/05-helm-packaging/kube-prometheus-stack-values.yaml
```

Then:

```bash
helm upgrade --install otel-shop . -n otel-shop --create-namespace
```

Verify:

```bash
kubectl get pods -n otel-shop
kubectl get servicemonitor,prometheusrule -n otel-shop
```

## Key values

| Value | Default | Purpose |
|---|---|---|
| `image.repository` | `10.20.30.160/library/otel-shop` | App image |
| `image.tag` | `1.0.0` | App image tag |
| `imagePullSecrets` | `[]` | Pull secrets for a private registry |
| `app.serviceNamespace` | `otel-shop` | Value of `OTEL_SERVICE_NAMESPACE` |
| `app.environment` | `kubernetes-lab` | Value of `DEPLOYMENT_ENVIRONMENT` |
| `app.tracesSampler` | `always_on` | OTel sampler |
| `services.frontend.replicas` | `1` | Per-service replica count |
| `services.<name>.env` | see values | Downstream service URLs |
| `services.<name>.resources` | `{}` | Per-service resource override |
| `app.resources` | 50m/96Mi → 500m/256Mi | Default app resources |
| `otelCollector.enabled` | `true` | Deploy the collector |
| `otelCollector.config` | OTLP → Jaeger | Collector configuration |
| `jaeger.enabled` | `true` | Deploy Jaeger |
| `jaeger.maxTraces` | `100000` | In-memory trace limit |
| `serviceMonitor.enabled` | `true` | Create the ServiceMonitor |
| `serviceMonitor.interval` | `15s` | Scrape interval |
| `prometheusRule.enabled` | `true` | Create alerts |
| `grafana.dashboard.enabled` | `true` | Create the dashboard ConfigMap |
| `ingress.enabled` | `false` | Expose the frontend through an Ingress |

## Per-service overrides

The `services` map is rendered in a loop. Add or disable a service, change its
replicas, or add environment variables:

```yaml
services:
  frontend:
    enabled: true
    replicas: 2
    env:
      CHECKOUT_URL: http://checkout:8080
  checkout:
    enabled: true
    env:
      INVENTORY_URL: http://inventory:8080
      PAYMENT_URL: http://payment:8080
  inventory:
    enabled: false
```

Keep `frontend`, `checkout`, `inventory`, and `payment` enabled together unless
you also change the downstream URL environment variables.

## Payment demo secret

The payment Deployment references `shop-secrets` with `optional: true`, so the
app starts without it. To create a demo secret through the chart:

```yaml
app:
  paymentSecret:
    create: true
    value: "replace-with-a-demo-value"
```

Or create it manually:

```bash
kubectl create secret generic shop-secrets -n otel-shop \
  --from-literal=payment-demo-key='replace-with-a-demo-value'
kubectl rollout restart deployment/payment -n otel-shop
```

## Grafana dashboard

The dashboard JSON lives in `files/otel-shop-dashboard.json`. Helm embeds it in
a ConfigMap with the label `grafana_dashboard: "1"`. The Grafana sidecar from
`kube-prometheus-stack` imports it automatically when configured with
`searchNamespace: ALL`.

The dashboard queries:

- `shop_http_requests_total`
- `shop_http_request_duration_seconds_bucket`
- `container_cpu_usage_seconds_total`
- `container_memory_working_set_bytes`

## Alerts

`templates/prometheusrule.yaml` creates:

- `OtelShopHighErrorRate`
- `OtelShopHighLatency`
- `OtelShopServiceDown`

Thresholds are configurable:

```yaml
prometheusRule:
  errorRateThreshold: 0.05           # 5%
  latencyThresholdSeconds: 1         # 1 second
  for: 5m
```

Disable alerts with:

```yaml
prometheusRule:
  enabled: false
```

## Upgrade and uninstall

```bash
helm upgrade otel-shop . -n otel-shop --reuse-values
helm uninstall otel-shop -n otel-shop
```

The Jaeger backend is in-memory. Uninstalling or restarting Jaeger deletes all
traces.

## Registry CA issue

If app Pods fail with:

```text
x509: certificate signed by unknown authority
```

the nodes' containerd does not trust the Harbor CA. See
[`../../docs/OBSERVABILITY.md`](../../docs/OBSERVABILITY.md#4-trust-harbors-certificate-on-every-node)
or run:

```bash
sudo ./labs/00-cluster-foundation/trust-harbor-ca.sh harbor-ca.crt
```

on each node.
