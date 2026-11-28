# Step 03 — Manual-First Observability Stack

This lab is prepared for later use; nothing is installed by creating these
files. Learn each component with plain Kubernetes manifests, then automate the
same manifests with Kustomize. Once comfortable here, continue to
[Step 04 — Kyverno Policy](../04-policy-kyverno/README.md),
[Step 05 — GitOps (Argo CD / Flux)](../05-gitops-argocd-flux/README.md), and
[Step 06 — Helm Packaging](../06-helm-packaging/README.md).

See the [file-by-file guide](FILE-GUIDE.md) for diagrams and details of every
manifest and configuration file, or open the editable diagram at
[`diagrams/observability-architecture.drawio`](diagrams/observability-architecture.drawio).

## Learning path (Step 03)

| Sub-step | Topic | Files |
|---|---|---|
| 1 | Check prerequisites, namespace and secrets | [manifests/01-prerequisites](manifests/01-prerequisites) |
| 2 | RustFS and S3 bucket | [manifests/02-rustfs](manifests/02-rustfs) |
| 3 | Prometheus and Thanos | [manifests/03-prometheus-thanos](manifests/03-prometheus-thanos) |
| 4 | Alloy metrics and traces | [manifests/04-alloy](manifests/04-alloy) |
| 5 | Grafana | [manifests/05-grafana](manifests/05-grafana) |
| 6 | Optional shop trace routing | Commands below |
| 7 | Kustomize automation | [manifests/kustomization.yaml](manifests/kustomization.yaml) |
| 8 | Optional multi-workspace Prometheus + Thanos | [manifests/06-multi-workspace](manifests/06-multi-workspace) |
| 9 | Troubleshooting and cleanup | Commands below |

## What you will build

```text
otel-shop /metrics ──┐
node-exporter ───────┼──> Alloy ── remote write ──> Prometheus
kube-state-metrics ──┘                                 │
                                                       ├──> Thanos sidecar ──> RustFS (S3)
                                                       │                         │
                                                       └──> Thanos Query <── Thanos Store
                                                                │
                                                             Grafana
apps ── OTLP traces ──> Alloy ── OTLP ──> existing Jaeger       │
                                            (trace UI)         │
                         Thanos Compactor ──> RustFS blocks ───┘
```

Prometheus keeps seven days locally. Its sidecar uploads two-hour blocks to
RustFS; the store gateway makes those blocks queryable and the single compactor
compacts them and applies a 30-day object-storage retention policy. The query
component combines recent and historical data. Grafana uses Thanos as its
default data source. Alloy scrapes metrics and can receive OTLP traces.

This is a **single-replica learning setup**, not HA or production-ready.
RustFS and Prometheus use node-local persistent storage; a lost node can mean
lost data. Object storage uses HTTP inside the cluster, with no encryption in
transit. Grafana, Alloy, and the query and write endpoints have no additional
network isolation. Do not expose them publicly or use real secrets or
production workloads. There are no alerts, dashboards, logs, backups, TLS,
or automated bucket creation in this lab.

## Step 3.1. Prerequisites and preparation

All commands below are for you to run **later**, from the repository root.
Review your context and manifests before executing anything:

```bash
kubectl config current-context
kubectl kustomize 03-observability-manual/manifests
```

Requirements:

- A Kubernetes cluster, `kubectl`, and a default `ReadWriteOnce` StorageClass.
  The lab requests 24 GiB in PVCs: 10 GiB each for RustFS and Prometheus,
  2 GiB each for Alloy and Grafana. Thanos store/compactor use additional
  temporary node disk space. Ensure image registries and cluster DNS are
  reachable from nodes.
- The existing `otel-shop` namespace, its four Services and Jaeger. Metrics are
  scraped through each Service, so multiple app replicas are **not** scraped
  individually in this simple exercise.
- Existing `monitoring` namespace with
  `monitoring-kube-state-metrics` and the `prometheus-node-exporter` Pods from
  the current Helm installation. Alloy discovers those Pods using a read-only
  Role in `monitoring`. If you remove that release, replace these dependencies.
- Permission to create resources in `observability-manual` and a Role and
  RoleBinding in `monitoring`. No existing release is modified by installation.

The existing shop's traces still use its original collector unless you
explicitly opt in in step 3.6. The existing monitoring stack continues to scrape
independently, so duplicate collection and extra resource use are expected.

### Create the namespace and secrets

Create a separate namespace and a private temporary directory on your
workstation. Keep secrets out of Git and do not use example/default passwords.

```bash
kubectl apply -f 03-observability-manual/manifests/01-prerequisites/namespace.yaml
umask 077
SECRET_DIR="$(mktemp -d)"
printf 'Secret files directory: %s\n' "$SECRET_DIR"
```

Create these three files in that directory using your preferred secure method:
`access-key`, `secret-key`, and `grafana-password`. Each must contain exactly
the desired value without a trailing newline; use unique strong credentials.
The RustFS access key must be at least 3 characters and its secret key at least
8 characters. Then create Kubernetes Secrets:

```bash
kubectl -n observability-manual create secret generic manual-rustfs-credentials \
  --from-file=access-key="$SECRET_DIR/access-key" \
  --from-file=secret-key="$SECRET_DIR/secret-key"
kubectl -n observability-manual create secret generic manual-grafana-credentials \
  --from-file=password="$SECRET_DIR/grafana-password"
```

These are Kubernetes Secrets, not encrypted Git secrets. Store and manage them
appropriately for your environment. Changing the Grafana Secret after its data
volume has been initialized does not reset the stored admin password.

## Step 3.2. Start RustFS and create the bucket

Read [rustfs.yaml](manifests/02-rustfs/rustfs.yaml): the StatefulSet runs RustFS with a PVC and the
Service exposes its S3 API and console only inside the cluster.

```bash
kubectl -n observability-manual apply -f 03-observability-manual/manifests/02-rustfs/rustfs.yaml
kubectl -n observability-manual rollout status statefulset/rustfs --timeout=5m
kubectl -n observability-manual port-forward svc/rustfs 9001:9001
```

Leave port-forward running in a terminal. Open <http://localhost:9001>, sign in
with the credentials from step 3.1, and create an empty bucket named `thanos`.
The bucket must exist before starting the Thanos components. Stop the
port-forward when finished.

Create `$SECRET_DIR/objstore.yml` using the following structure and the **same**
RustFS credentials (quote YAML values appropriately):

```yaml
type: S3
config:
  bucket: thanos
  endpoint: rustfs.observability-manual.svc.cluster.local:9000
  access_key: "YOUR_ACCESS_KEY"
  secret_key: "YOUR_SECRET_KEY"
  insecure: true
  bucket_lookup_type: path
```

```bash
kubectl -n observability-manual create secret generic manual-thanos-objstore \
  --from-file=objstore.yml="$SECRET_DIR/objstore.yml"
```

Remove those four local secret files securely according to your workstation's
policies once the Kubernetes Secrets are verified. Preserve credentials in your
approved secret manager; removing them from the workstation does not remove
them from Kubernetes.

## Step 3.3. Start Prometheus and Thanos

Read [prometheus.yml](manifests/03-prometheus-thanos/prometheus.yml), [prometheus.yaml](manifests/03-prometheus-thanos/prometheus.yaml), and
[thanos.yaml](manifests/03-prometheus-thanos/thanos.yaml). Prometheus enables its remote-write receiver and
disables local block compaction by setting both block durations to two hours,
as required for sidecar uploads. Its external labels identify the data source.

For the manual stage, create the un-hashed ConfigMap explicitly:

```bash
kubectl -n observability-manual create configmap manual-prometheus-config \
  --from-file=03-observability-manual/manifests/03-prometheus-thanos/prometheus.yml
kubectl -n observability-manual apply -f 03-observability-manual/manifests/03-prometheus-thanos/prometheus.yaml
kubectl -n observability-manual apply -f 03-observability-manual/manifests/03-prometheus-thanos/thanos.yaml
kubectl -n observability-manual rollout status statefulset/prometheus --timeout=5m
kubectl -n observability-manual rollout status deployment/thanos-store --timeout=5m
kubectl -n observability-manual rollout status deployment/thanos-query --timeout=5m
kubectl -n observability-manual rollout status deployment/thanos-compact --timeout=5m
```

Open the Thanos query UI with
`kubectl -n observability-manual port-forward svc/thanos-query 9090:9090`.
Visit <http://localhost:9090>, check **Stores**, and query `up`. The sidecar
should appear; the store gateway may have no blocks until the first upload.
Inspect `kubectl -n observability-manual logs statefulset/prometheus -c thanos-sidecar`
if it cannot access the bucket. Uploads are not immediate: allow at least two
hours plus the shipping interval. Check the bucket for blocks in the RustFS
console and check store-gateway logs. Store synchronization can take more time.

## Step 3.4. Start Alloy

Read [config.alloy](manifests/04-alloy/config.alloy) and [alloy.yaml](manifests/04-alloy/alloy.yaml). The remote-write
WAL is on a PVC; Alloy also receives OTLP gRPC/HTTP traces and exports them to
the existing Jaeger. It does not collect OTLP metrics or logs in this example.
The separate [monitoring-rbac.yaml](manifests/04-alloy/monitoring-rbac.yaml) grants pod discovery
in the existing `monitoring` namespace.

```bash
kubectl -n observability-manual create configmap manual-alloy-config \
  --from-file=03-observability-manual/manifests/04-alloy/config.alloy
kubectl apply -f 03-observability-manual/manifests/04-alloy/monitoring-rbac.yaml
kubectl -n observability-manual apply -f 03-observability-manual/manifests/04-alloy/alloy.yaml
kubectl -n observability-manual rollout status deployment/alloy --timeout=5m
kubectl -n observability-manual port-forward svc/alloy 12345:12345
```

Visit <http://localhost:12345> to inspect component health and discovered
targets. In Thanos query `up`, `node_uname_info`, and a
`kube_state_metrics` target via `up`. The `up` series shows whether each scrape
succeeds. It can take a scrape interval for data to appear.

## Step 3.5. Start Grafana

Read [datasources.yaml](manifests/05-grafana/datasources.yaml) and [grafana.yaml](manifests/05-grafana/grafana.yaml):
the data source is provisioned and Grafana's own data is persistent.

```bash
kubectl -n observability-manual create configmap manual-grafana-datasources \
  --from-file=03-observability-manual/manifests/05-grafana/datasources.yaml
kubectl -n observability-manual apply -f 03-observability-manual/manifests/05-grafana/grafana.yaml
kubectl -n observability-manual rollout status deployment/grafana --timeout=5m
kubectl -n observability-manual port-forward svc/grafana 3000:3000
```

Visit <http://localhost:3000>, log in as `admin` with your chosen password,
and use Explore with the Thanos data source to query `up` and
`node_uname_info`. There are no preloaded dashboards; build one as an exercise.

## Step 3.6. Optional: send shop traces through Alloy

This step **changes the existing Helm-managed app Deployments** and restarts
their Pods. Do it only when you are ready; it is not needed for the metrics
exercise. Before changing anything, inspect whether the deployments already
have an explicit `OTEL_EXPORTER_OTLP_ENDPOINT` override. Record any existing
values so they can be restored. An explicit environment variable overrides
the shop ConfigMap's endpoint.

```bash
kubectl -n otel-shop set env deployment/frontend deployment/checkout \
  deployment/inventory deployment/payment \
  OTEL_EXPORTER_OTLP_ENDPOINT=http://alloy.observability-manual.svc.cluster.local:4317
kubectl -n otel-shop rollout status deployment/frontend --timeout=5m
kubectl -n otel-shop rollout status deployment/checkout --timeout=5m
kubectl -n otel-shop rollout status deployment/inventory --timeout=5m
kubectl -n otel-shop rollout status deployment/payment --timeout=5m
```

Port-forward `svc/frontend` in `otel-shop` on 8080, make requests to
<http://localhost:8080/>, and use the existing Jaeger UI
(`kubectl -n otel-shop port-forward svc/jaeger 16686:16686`) to find the
traces. Check Alloy's trace components and logs if traces do not arrive.

If there were no pre-existing explicit overrides, revert to the chart's
ConfigMap endpoint with:

```bash
kubectl -n otel-shop set env deployment/frontend deployment/checkout \
  deployment/inventory deployment/payment OTEL_EXPORTER_OTLP_ENDPOINT-
```

Otherwise restore the recorded values instead. A later Helm upgrade can also
overwrite these manual overrides. Revert before removing Alloy.

## Step 3.7. Automate the same manifests with Kustomize

Kustomize generates content-hashed ConfigMaps and rewrites the workload
references, so config changes roll out on the next apply. Compare its output
with the individual files first:

```bash
kubectl kustomize 03-observability-manual/manifests
kubectl apply -k 03-observability-manual/manifests
kubectl apply -f 03-observability-manual/manifests/04-alloy/monitoring-rbac.yaml
```

Kustomize does not create secrets or the bucket. Do steps 3.1–3.2 first. The three
un-hashed ConfigMaps created in the manual stage remain unused; they can be
removed after checking that the new workloads are healthy. Kustomize does not
automatically prune old generated ConfigMaps. The monitoring Role is separate
because it lives in another namespace. Check the rollout commands above again.

## Step 3.8. Optional: Multi-workspace Prometheus + Thanos federation

On a shared on-prem platform serving multiple teams, you want each team to
scrape only its own namespace (hard RBAC boundary) while letting platform
engineers query across every workspace from one central Thanos Query endpoint.

Files in [`manifests/06-multi-workspace/`](manifests/06-multi-workspace):
- [`workspaces.yaml`](manifests/06-multi-workspace/workspaces.yaml): creates `workspace-team-a` and `workspace-team-b` namespaces with namespace-scoped `ServiceAccount`, `Role`, and `RoleBinding` (each Prometheus can only discover Pods/Services in its own namespace).
- [`prometheus-workspaces.yaml`](manifests/06-multi-workspace/prometheus-workspaces.yaml): deploys a lightweight Prometheus + Thanos Sidecar per workspace, stamping `external_labels: { workspace: team-a | team-b }`.
- [`thanos-query-multi-workspace.yaml`](manifests/06-multi-workspace/thanos-query-multi-workspace.yaml): deploys `thanos-query-global` aggregating the platform Prometheus, Thanos Store, and both team workspace sidecars, plus a `grafana-workspace-datasources` ConfigMap with separate per-team and global datasources.

```bash
# Review and apply the multi-workspace add-on
kubectl kustomize 03-observability-manual/manifests/06-multi-workspace
kubectl apply -k 03-observability-manual/manifests/06-multi-workspace

# Wait for both team workspaces and global Thanos Query
kubectl -n workspace-team-a rollout status deploy/prometheus-team-a --timeout=5m
kubectl -n workspace-team-b rollout status deploy/prometheus-team-b --timeout=5m
kubectl -n observability-manual rollout status deploy/thanos-query-global --timeout=5m

# Inspect all federated stores (platform + team-a + team-b)
kubectl -n observability-manual port-forward svc/thanos-query-global 19090:9090
# Open http://localhost:19090 -> Stores, and query: count by (workspace) (up)
```

Cleanup the multi-workspace add-on separately:

```bash
kubectl delete -k 03-observability-manual/manifests/06-multi-workspace
```

## Step 3.9. Troubleshooting and cleanup

- `Pending` PVCs: inspect `kubectl -n observability-manual describe pvc` and
  the default StorageClass and node capacity.
- `ImagePullBackOff`: inspect Pod events and registry/network access.
- RustFS cannot write: inspect its Pod logs and volume permissions; the
  manifest requests `fsGroup: 10001`.
- Sidecar/store/compactor failures: verify the bucket exists, credentials and
  endpoint match, and inspect the relevant container logs. Never run more than
  one compactor against the same bucket.
- Missing node metrics: verify the existing node-exporter Pods, the
  cross-namespace RoleBinding, and Alloy component health.
- Missing traces: verify the optional app override, Alloy exporter health and
  Jaeger. Jaeger in the existing shop stores traces in memory.

When finished, first restore any app endpoint override and stop any GitOps
reconciliation (Step 05). The following deletes the manual namespace, its
Secrets and PVCs, and therefore **permanently deletes the lab's stored data**
according to the StorageClass reclaim policy. It also removes only this lab's
Role and RoleBinding from `monitoring`; existing Helm releases are not
uninstalled.

```bash
kubectl delete -f 03-observability-manual/manifests/04-alloy/monitoring-rbac.yaml
kubectl delete namespace observability-manual
```

Clean up any remaining private local secret files.

## Next steps

- [Step 04 — Policy-as-Code with Kyverno](../04-policy-kyverno/README.md)
- [Step 05 — GitOps with Argo CD and Flux CD](../05-gitops-argocd-flux/README.md)
- [Step 06 — Helm Packaging](../06-helm-packaging/README.md)
- [Step 07 — Rancher & Fleet Multi-Cluster Roadmap](../07-fleet-rancher-roadmap/README.md)

References: [Thanos sidecar](https://thanos.io/v0.39/components/sidecar.md/),
[Thanos object storage](https://thanos.io/v0.39/thanos/storage.md/),
[Alloy documentation](https://grafana.com/docs/alloy/latest/), and
[RustFS installation](https://docs.rustfs.com/en/installation/container/docker).
