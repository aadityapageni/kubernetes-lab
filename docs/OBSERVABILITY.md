# Observability Lab Guide: OTel Shop on Kubernetes

This guide installs and explains a complete observability learning stack for the
`otel-shop` application:

- **Metrics**: Prometheus via `kube-prometheus-stack`
- **Dashboards and alerting UI**: Grafana and Alertmanager
- **Traces**: OpenTelemetry Collector → Jaeger
- **Kubernetes metrics**: node-exporter and kube-state-metrics
- **App resources**: Helm chart `06-helm-packaging/charts/otel-shop`

The stack is deliberately simple and lab-oriented. It is not a production
observability design.

---

## 1. Architecture

```text
curl
  │
  ▼
frontend ──→ checkout ──→ inventory
                  │
                  └────→ payment

Every app:
  ├── /metrics ──→ Prometheus ──→ Grafana / Alertmanager
  └── OTLP/gRPC ──→ otel-collector ──→ Jaeger
```

Request flow:

1. `frontend` calls `checkout`.
2. `checkout` calls `inventory` and `payment`.
3. Every service exposes Prometheus metrics on `/metrics`.
4. Every service exports OTLP/gRPC spans to the collector.
5. The collector batches spans and exports them to Jaeger.

Namespaces:

| Namespace | Contents |
|---|---|
| `monitoring` | Prometheus, Grafana, Alertmanager, Prometheus Operator, node-exporter, kube-state-metrics |
| `otel-shop` | frontend, checkout, inventory, payment, OTel Collector, Jaeger |

The repository's older `observability` namespace contains the original
Kustomize deployment. This guide does not modify it. Remove it separately if it
is no longer needed. See [Cleanup](#11-cleanup).

---

## 2. Repository layout

```text
01-cluster-foundation/
└── scripts/
    └── trust-harbor-ca.sh                 # node-level registry CA helper

06-helm-packaging/
├── README.md
├── charts/
│   └── otel-shop/
│       ├── Chart.yaml
│       ├── README.md
│       ├── values.yaml
│       ├── files/
│       │   └── otel-shop-dashboard.json
│       └── templates/
│           ├── _helpers.tpl
│           ├── configmap.yaml
│           ├── deployment.yaml
│           ├── service.yaml
│           ├── serviceaccount.yaml
│           ├── secret.yaml
│           ├── ingress.yaml
│           ├── servicemonitor.yaml
│           ├── prometheusrule.yaml
│           ├── grafana-dashboard.yaml
│           ├── otel-collector-configmap.yaml
│           ├── otel-collector.yaml
│           └── jaeger.yaml
├── values/
│   ├── kube-prometheus-stack-values.yaml
│   └── monitoring-values.yaml             # minimal old lab values
├── manifests/
│   └── servicemonitor.yaml                # standalone example from the old lab
└── scripts/
    └── install.sh
```

The chart deploys four app Deployments, four Services, the collector, Jaeger,
the `ServiceMonitor`, the `PrometheusRule`, and the Grafana dashboard ConfigMap.

---

## 3. Prerequisites

- Kubernetes cluster with `kubectl`
- Helm 3.x
- At least 3 worker-visible nodes or equivalent capacity
- A default StorageClass that supports `ReadWriteOnce` PVCs
- The app image available in a registry the nodes can pull from
- Access to run `sudo` on each node if your registry uses a private CA
- `monitoring.coreos.com` CRDs come from `kube-prometheus-stack`; install that
  chart before the app chart

This guide assumes:

```text
Registry: 10.20.30.160
Image:    10.20.30.160/library/otel-shop:1.0.0
```

If your image differs, change `image.repository` and `image.tag` in
`06-helm-packaging/charts/otel-shop/values.yaml`.

---

## 4. Trust Harbor's certificate on every node

This is the most common failure in this lab. Kubernetes nodes pull images with
containerd, not with your laptop's Docker client. Harbor's certificate is signed
by a private CA, so each node must trust it.

Symptom:

```text
Failed to pull image "...": tls: failed to verify certificate:
x509: certificate signed by unknown authority
```

### 4.1 Extract the CA

The Harbor ingress secret contains the CA:

```bash
kubectl get secret -n harbor harbor-ingress \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > harbor-ca.crt
```

Verify it:

```bash
openssl x509 -in harbor-ca.crt -noout -subject -issuer -dates
```

### 4.2 Configure containerd on each node

On **every** node (`ubuntu2404`, `worker1`, `worker2`):

```bash
sudo ./01-cluster-foundation/scripts/trust-harbor-ca.sh /path/to/harbor-ca.crt
```

The script:

1. Creates `/etc/containerd/certs.d/10.20.30.160/`.
2. Copies the CA to `ca.crt`.
3. Writes `hosts.toml` for the Harbor endpoint.
4. Ensures containerd's `config_path` points at `/etc/containerd/certs.d`.
5. Restarts containerd.

You can override the registry:

```bash
sudo REGISTRY=10.20.30.160 ./01-cluster-foundation/scripts/trust-harbor-ca.sh harbor-ca.crt
```

Manual equivalent:

```bash
sudo mkdir -p /etc/containerd/certs.d/10.20.30.160
sudo cp harbor-ca.crt /etc/containerd/certs.d/10.20.30.160/ca.crt

sudo tee /etc/containerd/certs.d/10.20.30.160/hosts.toml >/dev/null <<'EOF'
server = "https://10.20.30.160"

[host."https://10.20.30.160"]
  capabilities = ["pull", "resolve"]
  ca = "/etc/containerd/certs.d/10.20.30.160/ca.crt"
EOF
```

Check the containerd registry configuration:

```bash
grep -A5 '\[plugins."io.containerd.grpc.v1.cri".registry\]' /etc/containerd/config.toml
```

It must include:

```toml
[plugins."io.containerd.grpc.v1.cri".registry]
  config_path = "/etc/containerd/certs.d"
```

Then restart:

```bash
sudo systemctl restart containerd
sudo systemctl status containerd --no-pager
```

Repeat on all nodes. The app Pods will recover automatically after the image
pull succeeds, or restart them explicitly:

```bash
kubectl rollout restart deployment/frontend deployment/checkout \
  deployment/inventory deployment/payment -n otel-shop
```

### 4.3 If Harbor is private

Harbor's `library` project is public in this lab, so no pull secret is needed.
If you make it private:

```bash
kubectl create secret docker-registry harbor-pull \
  --namespace otel-shop \
  --docker-server=10.20.30.160 \
  --docker-username=admin \
  --docker-password='Harbor12345'
```

Then set:

```yaml
imagePullSecrets:
  - name: harbor-pull
```

CA trust is still required. A pull secret does not solve `x509` errors.

---

## 5. Install the monitoring stack

Use the supplied values file. It configures persistent storage, enables
cross-namespace ServiceMonitor discovery, exposes Grafana through a
LoadBalancer, and keeps resource requests modest.

```bash
helm upgrade --install monitoring \
  oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace \
  --version 92.17.1 \
  -f 06-helm-packaging/values/kube-prometheus-stack-values.yaml
```

Or run the helper:

```bash
./06-helm-packaging/scripts/install.sh --monitoring-only
```

Check status:

```bash
kubectl get pods -n monitoring
kubectl get svc -n monitoring
kubectl get pvc -n monitoring
```

Expected Grafana service:

```bash
kubectl get svc -n monitoring monitoring-grafana
```

Example:

```text
NAME                 TYPE           CLUSTER-IP     EXTERNAL-IP    PORT(S)
monitoring-grafana   LoadBalancer   10.111.51.85   10.20.30.161   80:30657/TCP
```

Grafana login:

```text
URL:      http://10.20.30.161
Username: admin
Password: admin
```

These are lab credentials. Change them before exposing Grafana anywhere real.

### Why these Prometheus values matter

```yaml
prometheus:
  prometheusSpec:
    serviceMonitorSelectorNilUsesHelmValues: false
    serviceMonitorSelector: {}
    serviceMonitorNamespaceSelector: {}
    ruleSelectorNilUsesHelmValues: false
    ruleSelector: {}
    ruleNamespaceSelector: {}
```

By default, the Prometheus Operator only discovers ServiceMonitors that carry
the Helm release label and live near the release. These empty selectors make
Prometheus discover `ServiceMonitor` and `PrometheusRule` resources in **all**
namespaces, including `otel-shop`.

Without these values, the app metrics targets exist but Prometheus ignores them.

---

## 6. Install the app chart

```bash
helm upgrade --install otel-shop 06-helm-packaging/charts/otel-shop \
  -n otel-shop --create-namespace
```

Or:

```bash
./06-helm-packaging/scripts/install.sh --app-only
```

Verify:

```bash
kubectl get pods -n otel-shop
kubectl get svc -n otel-shop
kubectl get servicemonitor,prometheusrule -n otel-shop
helm list -n otel-shop
```

Expected workloads:

| Kind | Names |
|---|---|
| Deployment | `frontend`, `checkout`, `inventory`, `payment`, `jaeger`, `otel-shop-otel-collector` |
| Service | `frontend`, `checkout`, `inventory`, `payment`, `jaeger`, `otel-shop-otel-collector` |
| ServiceMonitor | `otel-shop-apps` |
| PrometheusRule | `otel-shop-alerts` |
| ConfigMap | app config, collector config, Jaeger config, Grafana dashboard |

All four app Pods should become `Running`. The collector and Jaeger should also
be `Running`.

---

## 7. Generate traffic

Port-forward the frontend:

```bash
kubectl port-forward -n otel-shop svc/frontend 8080:8080
```

In another terminal, generate normal, failing, and slow requests:

```bash
curl http://localhost:8080/
curl -i 'http://localhost:8080/?fail=payment'
curl 'http://localhost:8080/?slow=payment'
```

For a continuous error stream:

```bash
while true; do
  curl -s 'http://localhost:8080/?fail=payment' >/dev/null
  sleep 0.2
done
```

For continuous normal traffic:

```bash
while true; do
  curl -s http://localhost:8080/ >/dev/null
  sleep 0.1
done
```

Stop with `Ctrl+C`.

---

## 8. Explore metrics, traces, and dashboards

### 8.1 Prometheus

```bash
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
```

Open <http://localhost:9090>.

- **Status → Targets**: confirm four shop targets are `UP`.
- **Status → Service Discovery**: confirm the `otel-shop` service discovery
  entries exist.
- **Alerts**: see the bundled alert rules.
- **Graph**: run the PromQL examples below.

Useful PromQL:

```promql
# Requests per second per service
sum by (service) (rate(shop_http_requests_total[5m]))

# 5xx ratio by service
sum by (service) (rate(shop_http_requests_total{status=~"5.."}[5m]))
/
sum by (service) (rate(shop_http_requests_total[5m]))

# p95 latency by service
histogram_quantile(
  0.95,
  sum by (le, service) (rate(shop_http_request_duration_seconds_bucket[5m]))
)

# Requests by service and status
sum by (service, status) (rate(shop_http_requests_total[5m]))

# App container CPU
sum by (pod) (
  rate(container_cpu_usage_seconds_total{namespace="otel-shop", container="app"}[5m])
)

# App container memory
sum by (pod) (
  container_memory_working_set_bytes{namespace="otel-shop", container="app"}
)

# Kubernetes pod readiness
kube_pod_status_ready{namespace="otel-shop", condition="true"}
```

### 8.2 Grafana

Open <http://10.20.30.161>.

Navigate to:

```text
Dashboards → OTel Shop → OTel Shop - RED Metrics
```

The dashboard shows:

- Request rate
- 5xx error ratio
- p95 latency
- Scrape targets up
- Requests per second by service
- p95 latency by service
- Responses by status code
- 5xx ratio by service
- App container CPU
- App container memory

The dashboard is delivered as a ConfigMap labeled `grafana_dashboard: "1"`.
Grafana's sidecar watches for that label and imports the JSON automatically.

Also explore the built-in Kubernetes dashboards under **Dashboards → Browse**.

### 8.3 Jaeger

```bash
kubectl port-forward -n otel-shop svc/jaeger 16686:16686
```

Open <http://localhost:16686>.

Steps:

1. Select service `frontend`.
2. Click **Find Traces**.
3. Open a trace.
4. Compare a normal trace with `?fail=payment` and `?slow=payment`.

What to look for:

- The full `frontend → checkout → inventory/payment` span tree.
- Error flags on the payment span for the failing request.
- Roughly 1.5 seconds added to the payment span for the slow request.
- Business spans such as `frontend.handle_request`, `inventory.check_stock`,
  and `payment.authorize`.

Jaeger uses in-memory storage. All traces disappear when the Jaeger Pod
restarts.

---

## 9. Alerts

The chart creates `PrometheusRule/otel-shop-alerts` with three rules:

| Alert | Condition | For |
|---|---|---|
| `OtelShopHighErrorRate` | 5xx ratio > 5% per service | 5m |
| `OtelShopHighLatency` | p95 latency > 1s per service | 5m |
| `OtelShopServiceDown` | Prometheus scrape target down | 2m |

View them:

```text
Prometheus → Alerts
```

To trigger:

```bash
while true; do
  curl -s 'http://localhost:8080/?fail=payment' >/dev/null
  sleep 0.2
done
```

After several minutes, `OtelShopHighErrorRate` should move to `pending` and then
`firing`. Alertmanager shows grouped notifications at:

```bash
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-alertmanager 9093:9093
```

Open <http://localhost:9093>.

No real notification receiver is configured by default. This is fine for
learning the rule lifecycle.

---

## 10. How the pieces connect

### Metrics path

```text
app /metrics
   ↑ scrape
ServiceMonitor/otel-shop-apps   (namespace otel-shop)
   ↑ discovered by
Prometheus                       (namespace monitoring)
   ↑ queried by
Grafana
```

The app Service must have:

```yaml
metadata:
  labels:
    monitoring: enabled
```

The ServiceMonitor selects:

```yaml
selector:
  matchLabels:
    monitoring: enabled
```

The ServiceMonitor also adds a `namespace` label to every sample via a target
relabeling rule. The bundled dashboard uses `namespace=~"$namespace"` to filter
metrics, so this relabeling is required for the dashboard to work.

### Trace path

```text
FastAPI app
   │ OTLP/gRPC :4317
   ▼
otel-shop-otel-collector
   │ OTLP/gRPC :4317
   ▼
Jaeger (memory storage) → Jaeger UI :16686
```

The app reads the collector endpoint from the `shop-config` ConfigMap:

```text
OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-shop-otel-collector:4317
OTEL_EXPORTER_OTLP_PROTOCOL=grpc
OTEL_TRACES_SAMPLER=always_on
```

### Grafana dashboard path

```text
06-helm-packaging/charts/otel-shop/files/otel-shop-dashboard.json
   ↓ embedded by Helm into
ConfigMap/otel-shop-dashboard (label grafana_dashboard=1)
   ↓ discovered by
Grafana sidecar
   ↓ imported as
Dashboard "OTel Shop - RED Metrics"
```

---

## 11. Cleanup

Remove the two Helm releases:

```bash
helm uninstall otel-shop -n otel-shop
helm uninstall monitoring -n monitoring
```

Remove the namespaces:

```bash
kubectl delete namespace otel-shop monitoring
```

Existing `local-path` volumes may leave host directories behind. Check the
node that hosted each PVC and remove the corresponding directory under:

```text
/var/lib/rancher/local-path-provisioner/
```

Remove the old Kustomize deployment separately, only after confirming nothing
else in the `observability` namespace is needed:

```bash
kubectl delete -k 02-core-app/manifests/base
```

This deletes the namespace and all resources defined in `02-core-app/manifests/base/`, including the
old app, collector, and Jaeger. It does not delete Helm releases.

---

## 12. Troubleshooting

### App Pods are `ErrImagePull`

Check the event:

```bash
kubectl describe pod -n otel-shop -l app.kubernetes.io/component=frontend
```

If you see `x509: certificate signed by unknown authority`, follow
[section 4](#4-trust-harbors-certificate-on-every-node).

### App Pods are `ImagePullBackOff` with `manifest unknown`

Verify the image exists:

```bash
curl -sk -u admin:Harbor12345 \
  'https://10.20.30.160/api/v2.0/projects/library/repositories/otel-shop/artifacts?page_size=10'
```

Check `image.repository` and `image.tag` in `06-helm-packaging/charts/otel-shop/values.yaml`.

### Prometheus shows no shop targets

Check the ServiceMonitor:

```bash
kubectl get servicemonitor -n otel-shop otel-shop-apps -o yaml
kubectl get endpoints -n otel-shop
```

Check that Prometheus has empty selectors:

```bash
kubectl get prometheus -n monitoring monitoring-kube-prometheus-prometheus \
  -o jsonpath='{.spec.serviceMonitorSelector}{"\n"}{.spec.serviceMonitorNamespaceSelector}{"\n"}'
```

Both should print `{}`.

### Grafana dashboard does not appear

Check the ConfigMap label and the Grafana sidecar logs:

```bash
kubectl get cm -n otel-shop otel-shop-dashboard --show-labels
kubectl logs -n monitoring deploy/monitoring-grafana -c grafana-sc-dashboard
```

The ConfigMap must have `grafana_dashboard: "1"`. The sidecar must search all
namespaces.

### Collector logs show export errors

```bash
kubectl logs -n otel-shop deploy/otel-shop-otel-collector
kubectl get svc -n otel-shop jaeger
```

The collector exports to `jaeger:4317` in the same namespace. If you renamed
the Jaeger Service, update `otelCollector.config.exporters.otlp/jaeger.endpoint`
in `values.yaml`.

### PVCs stay `Pending`

```bash
kubectl get pvc -n monitoring
kubectl get storageclass
kubectl describe pvc -n monitoring monitoring-grafana
```

This lab assumes `local-path` is the default StorageClass. If yours differs,
change `storageClassName` in:

- `06-helm-packaging/values/kube-prometheus-stack-values.yaml`
- `06-helm-packaging/charts/otel-shop/values.yaml` if you enable app persistence later

### Grafana LoadBalancer has no external IP

```bash
kubectl get svc -n monitoring monitoring-grafana
```

Your cluster may not have a LoadBalancer implementation. Use port-forward
instead:

```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80
```

Then open <http://localhost:3000>.

---

## 13. Limitations and next steps

Limitations:

- Jaeger storage is in-memory.
- No log aggregation is installed.
- Grafana uses default lab credentials.
- Prometheus, Alertmanager, and Jaeger are not exposed with TLS.
- Prometheus uses a single replica and local storage.
- The default StorageClass is `local-path`; Pods and PVCs are node-affine.

Suggested next steps:

1. Add Loki and Grafana Alloy for logs, then correlate traces and logs.
2. Add Tempo or a durable Jaeger backend for long-term traces.
3. Add TLS and authentication to Grafana, Prometheus, and Jaeger.
4. Configure Alertmanager receivers (email, Slack, webhook).
5. Add a PodDisruptionBudget and multiple Prometheus replicas.
6. Replace `local-path` with network-backed storage for production-like labs.
7. Add synthetic traffic with a CronJob or k6 to keep dashboards useful.

---

## 14. Quick reference

```bash
# Installed releases
helm list -A

# App
kubectl get pods,svc -n otel-shop
kubectl get servicemonitor,prometheusrule -n otel-shop
kubectl port-forward -n otel-shop svc/frontend 8080:8080
kubectl port-forward -n otel-shop svc/jaeger 16686:16686

# Monitoring
kubectl get pods,svc -n monitoring
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-alertmanager 9093:9093

# Logs
kubectl logs -n otel-shop deploy/otel-shop-otel-collector
kubectl logs -n otel-shop deploy/jaeger
kubectl logs -n otel-shop deploy/frontend
```

Grafana:

```text
http://10.20.30.161
admin / admin
```
