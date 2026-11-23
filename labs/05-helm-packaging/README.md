# Step 5 — Helm Packaging (`kube-prometheus-stack` + `otel-shop`)

After practicing the manual manifests in
[Step 2 — Manual-First Observability](../02-observability-manual/README.md) and
GitOps in [Step 4 — Argo CD & Flux](../04-gitops-argocd-flux/README.md), this
step shows how the same observability concepts are packaged with **Helm**.

For deep explanations, PromQL examples, and troubleshooting, read
[`../../docs/OBSERVABILITY.md`](../../docs/OBSERVABILITY.md).

## Architecture

```mermaid
flowchart TB
    subgraph mon["Namespace: monitoring (kube-prometheus-stack)"]
        op["Prometheus Operator"] --> prom["Prometheus"]
        prom --> am["Alertmanager"]
        prom --> graf["Grafana (LoadBalancer)"]
        ne["node-exporter (DaemonSet)"] --> prom
        ksm["kube-state-metrics"] --> prom
    end
    subgraph shop["Namespace: otel-shop (charts/otel-shop)"]
        apps["frontend -> checkout -> inventory + payment"]
        otel["OTel Collector"] --> jaeger["Jaeger"]
        apps -- OTLP --> otel
        apps -- "/metrics (ServiceMonitor)" --> prom
    end
```

## 1. Install the Prometheus stack

```bash
./install.sh --monitoring-only
```

This installs `kube-prometheus-stack` as release `monitoring` in namespace
`monitoring`, using `kube-prometheus-stack-values.yaml`.

## 2. Trust Harbor's CA on each Kubernetes node

Extract the CA on your workstation:

```bash
kubectl get secret -n harbor harbor-ingress \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > harbor-ca.crt
```

Copy `harbor-ca.crt` and `../00-cluster-foundation/trust-harbor-ca.sh` to each node, then run:

```bash
sudo REGISTRY=10.20.30.160 ./trust-harbor-ca.sh harbor-ca.crt
```

Repeat on every node. This updates containerd's registry configuration and
restarts containerd. Running containers normally survive the restart, but
expect brief runtime disruption.

## 3. Install the app

```bash
./install.sh --app-only
```

Or both at once:

```bash
./install.sh
```

## 4. Verify

```bash
kubectl get pods -n otel-shop
kubectl get servicemonitor,prometheusrule -n otel-shop
kubectl get pods -n monitoring
kubectl get svc -n monitoring monitoring-grafana
```

Expected:

- Six `otel-shop` Pods `Running`
- Four shop targets `UP` in Prometheus
- Grafana dashboard `OTel Shop - RED Metrics`

## 5. Open the UIs

```bash
# Frontend
kubectl port-forward -n otel-shop svc/frontend 8080:8080

# Jaeger
kubectl port-forward -n otel-shop svc/jaeger 16686:16686

# Prometheus
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-prometheus 9090:9090

# Alertmanager
kubectl port-forward -n monitoring svc/monitoring-kube-prometheus-alertmanager 9093:9093
```

Grafana:

```text
http://10.20.30.161
admin / admin
```

Generate traffic:

```bash
curl http://localhost:8080/
curl -i 'http://localhost:8080/?fail=payment'
curl 'http://localhost:8080/?slow=payment'
```

## 6. Remove

```bash
helm uninstall otel-shop -n otel-shop
helm uninstall monitoring -n monitoring
kubectl delete namespace otel-shop monitoring
```

## Files

| File | Purpose |
|---|---|
| `install.sh` | Install monitoring and/or app via Helm |
| `kube-prometheus-stack-values.yaml` | Prometheus/Grafana/Alertmanager values |
| `servicemonitor.yaml` | Old standalone ServiceMonitor example |
| `monitoring-values.yaml` | Minimal old lab values |

> Note: `trust-harbor-ca.sh` now lives in
> [`../00-cluster-foundation/trust-harbor-ca.sh`](../00-cluster-foundation/trust-harbor-ca.sh).

## Next step

Explore [Step 6 — Rancher & Fleet Multi-Cluster Roadmap](../06-fleet-rancher-roadmap/README.md).

## Notes

- The old `observability` namespace is not touched by these scripts.
- Jaeger storage is in-memory.
- Grafana credentials are lab defaults. Change them before exposing the service.
- The app chart creates its own `ServiceMonitor`; the standalone
  `servicemonitor.yaml` is only a reference from the earlier lab.
