# Step 06 — Helm Packaging (`kube-prometheus-stack` + `otel-shop`)

After practicing the manual manifests in
[Step 03 — Manual-First Observability](../03-observability-manual/README.md) and
GitOps in [Step 05 — Argo CD & Flux](../05-gitops-argocd-flux/README.md), this
step shows how the same observability concepts are packaged with **Helm**.

For deep explanations, PromQL examples, and troubleshooting, read
[`../docs/OBSERVABILITY.md`](../docs/OBSERVABILITY.md).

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
./06-helm-packaging/scripts/install.sh --monitoring-only
```

This installs `kube-prometheus-stack` as release `monitoring` in namespace
`monitoring`, using [`values/kube-prometheus-stack-values.yaml`](values/kube-prometheus-stack-values.yaml).

## 2. Trust Harbor's CA on each Kubernetes node

Extract the CA on your workstation:

```bash
kubectl get secret -n harbor harbor-ingress \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > harbor-ca.crt
```

Copy `harbor-ca.crt` and `01-cluster-foundation/scripts/trust-harbor-ca.sh` to each node, then run:

```bash
sudo REGISTRY=10.20.30.160 ./trust-harbor-ca.sh harbor-ca.crt
```

Repeat on every node. This updates containerd's registry configuration and
restarts containerd. Running containers normally survive the restart, but
expect brief runtime disruption.

## 3. Install the app

```bash
./06-helm-packaging/scripts/install.sh --app-only
```

Or both at once:

```bash
./06-helm-packaging/scripts/install.sh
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

## 6. Multi-workspace ServiceMonitors & Velero on-prem backups

### Multi-workspace Prometheus Operator monitors (`manifests/prometheus-multi-workspace-monitors.yaml`)

Because [`values/kube-prometheus-stack-values.yaml`](values/kube-prometheus-stack-values.yaml)
sets empty namespace selectors, teams can self-serve their own `ServiceMonitor`
and `PrometheusRule` objects inside their own namespaces (`workspace-team-a`,
`workspace-team-b`) with automatic `workspace` label injection:

```bash
# Requires namespaces workspace-team-a and workspace-team-b (Step 03.8) + kube-prometheus-stack CRDs
kubectl apply -f 06-helm-packaging/manifests/prometheus-multi-workspace-monitors.yaml
kubectl get servicemonitor,prometheusrule -A -l workspace
```

### Cluster & PV disaster recovery with Velero (`values/velero-values.yaml`, `manifests/velero-schedule.yaml`)

Back up Kubernetes manifests and PersistentVolumes to your on-prem S3 store
(RustFS/MinIO) using Velero + Kopia:

```bash
# 1. Create bucket `velero-backups` in RustFS, then create the S3 credentials Secret
kubectl create namespace velero
kubectl -n velero create secret generic velero-s3-credentials \
  --from-file=cloud=/path/to/velero-credentials

# 2. Install Velero with Helm
helm repo add vmware-tanzu https://vmware-tanzu.github.io/helm-charts
helm repo update
helm upgrade --install velero vmware-tanzu/velero \
  -n velero --create-namespace \
  --version 8.7.1 \
  -f 06-helm-packaging/values/velero-values.yaml

# 3. Apply the daily backup schedule and trigger an on-demand test backup
kubectl apply -f 06-helm-packaging/manifests/velero-schedule.yaml
kubectl -n velero get backupstoragelocation,schedule
```

## 7. Remove

```bash
helm uninstall otel-shop -n otel-shop
helm uninstall monitoring -n monitoring
kubectl delete namespace otel-shop monitoring
```

## Folder structure

| Path | Purpose |
|---|---|
| [`charts/otel-shop/`](charts/otel-shop/README.md) | Helm chart for `otel-shop`, OTel Collector, Jaeger, ServiceMonitor, alerts & Grafana dashboard |
| [`values/kube-prometheus-stack-values.yaml`](values/kube-prometheus-stack-values.yaml) | Prometheus/Grafana/Alertmanager Helm values (cluster-wide ServiceMonitor/Rule discovery) |
| [`values/monitoring-values.yaml`](values/monitoring-values.yaml) | Minimal reference Helm values |
| [`values/velero-values.yaml`](values/velero-values.yaml) | Velero Helm values backed by on-prem S3 (RustFS/MinIO) with Kopia PV backups |
| [`manifests/servicemonitor.yaml`](manifests/servicemonitor.yaml) | Standalone ServiceMonitor example for the `observability` namespace |
| [`manifests/prometheus-multi-workspace-monitors.yaml`](manifests/prometheus-multi-workspace-monitors.yaml) | Multi-workspace `ServiceMonitor` & `PrometheusRule` examples for `workspace-team-a` / `workspace-team-b` |
| [`manifests/velero-schedule.yaml`](manifests/velero-schedule.yaml) | Daily Velero backup `Schedule` for core app & workspace namespaces |
| [`scripts/install.sh`](scripts/install.sh) | Install monitoring stack and/or `otel-shop` via Helm |

> Note: `trust-harbor-ca.sh` lives in
> [`../01-cluster-foundation/scripts/trust-harbor-ca.sh`](../01-cluster-foundation/scripts/trust-harbor-ca.sh).

## Next step

Explore [Step 07 — Rancher & Fleet Multi-Cluster Roadmap](../07-fleet-rancher-roadmap/README.md).

## Notes

- The old `observability` namespace is not touched by these scripts.
- Jaeger storage is in-memory.
- Grafana credentials are lab defaults. Change them before exposing the service.
- The app chart creates its own `ServiceMonitor`; the standalone
  `manifests/servicemonitor.yaml` is only a reference from the earlier step.
