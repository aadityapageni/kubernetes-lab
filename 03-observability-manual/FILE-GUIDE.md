# File-by-file guide

Start with the [numbered lab](README.md) for the order of operations and
commands. This reference explains the files, their relationships, and what to
look for while reading them. The diagrams describe the intended configuration;
they do not imply that anything has been deployed.

## Step 3.1: namespace

### [manifests/01-prerequisites/namespace.yaml](manifests/01-prerequisites/namespace.yaml)

```text
Namespace: observability-manual
  ├─ observability workloads, Services, PVCs and ConfigMaps
  └─ manually created Secrets
```

`apiVersion: v1` and `kind: Namespace` create the boundary in which the new
stack lives. `metadata.name` is referenced explicitly by the cross-namespace
RoleBinding, Kyverno policy and example Pods. A namespace provides name
scoping, **not** network isolation. Secrets and the RustFS bucket are not in
this file: create them separately as described in step 3.1–3.2.

## Step 3.2: object storage

### [manifests/02-rustfs/rustfs.yaml](manifests/02-rustfs/rustfs.yaml)

```text
Thanos --S3 HTTP:9000--> Service rustfs --> StatefulSet rustfs --> data PVC
Browser --port-forward:9001-----------> RustFS console
                                           ^
                                      credential Secret
```

The Service selects Pods labeled `app: manual-rustfs` and exposes the S3 and
console ports inside the cluster. The single-replica StatefulSet supplies the
stable workload identity and a 10 GiB `ReadWriteOnce` volume. The data volume
is mounted at `/data`; `fsGroup: 10001` allows the RustFS container to write
where supported by the storage driver. The environment obtains access and
secret keys from `manual-rustfs-credentials`; the values are never in Git.
`/health` is the readiness check. The Service alone does not create a bucket:
the learner creates `thanos` in the console before starting Thanos.

## Step 3.3: metrics storage and query

### [manifests/03-prometheus-thanos/prometheus.yml](manifests/03-prometheus-thanos/prometheus.yml)

```text
Prometheus --scrape /metrics--> itself
           --external labels--> cluster=kubernetes-lab, prometheus=observability-manual
Alloy ------------------------> remote-write receiver (configured in workload)
```

`global.scrape_interval` sets the default scrape period. `external_labels`
identify this Prometheus when Thanos stores and queries its blocks. Use unique
labels if adding another independent Prometheus; otherwise streams can be
mistaken for the same source. `scrape_configs` includes Prometheus itself.
Alloy's scrape targets are configured separately, not here. This file is loaded
into a ConfigMap: directly as `manual-prometheus-config` in the manual stage,
or as a content-hashed ConfigMap in the Kustomize stage.

### [manifests/03-prometheus-thanos/prometheus.yaml](manifests/03-prometheus-thanos/prometheus.yaml)

```text
                    same Pod, same /prometheus PVC
Alloy --> Prometheus :9090 ---- blocks ----> Thanos sidecar :10901
                                               |
                                               +--> RustFS / thanos bucket
```

The Service exposes Prometheus HTTP and the sidecar's StoreAPI gRPC port. The
StatefulSet runs one Prometheus container and one Thanos sidecar sharing the
10 GiB volume. Prometheus receives remote write and retains local data for
seven days. Equal two-hour minimum and maximum block durations disable local
compaction so the sidecar can ship blocks; the separate compactor handles
object-store compaction. The sidecar reads `manual-thanos-objstore` and connects
to the local Prometheus API. Both containers must be ready for the Pod to be
ready. If the bucket or credentials are missing, inspect both container logs.

### [manifests/03-prometheus-thanos/thanos.yaml](manifests/03-prometheus-thanos/thanos.yaml)

```text
Prometheus sidecar --StoreAPI--┐
                              ├--> Thanos Query :9090 --> Grafana
RustFS --> Thanos Store ------┘
   ^
   └------- Thanos Compactor (exactly one)
```

There are three Deployments. Store gateway reads historical blocks through the
object-store Secret and exposes StoreAPI on 10901. Query contacts both the
sidecar and store gateway and exposes the Prometheus-compatible HTTP API.
Compactor works on the shared bucket, performs compaction/downsampling and
applies the 30-day retention settings for raw, five-minute and one-hour
resolution data. `Recreate` prevents the deployment rollout from overlapping
two compactors; never run another compactor against this bucket. Store and
compactor scratch directories use `emptyDir` and `fsGroup: 65534`; their
scratch data is discarded when Pods are removed, but the object blocks are in
RustFS. They still require enough temporary disk space. Querying immediately
after install tests recent data, not long-term storage: wait for block upload
and store synchronization.

## Step 3.4: collection

### [manifests/04-alloy/config.alloy](manifests/04-alloy/config.alloy)

```text
shop Services -----------┐
kube-state-metrics ------┼--> prometheus.scrape --> remote_write --> Prometheus
discovered node Pods ----┘

OTLP gRPC/HTTP --> receiver --> batch --> OTLP exporter --> Jaeger
```

The remote-write component points to the new Prometheus receiver. The shop
targets are explicit Service DNS names; they demonstrate connectivity but do
not collect each app replica independently. The kube-state-metrics Service
belongs to the existing monitoring installation. Kubernetes Pod discovery is
limited to that namespace; relabeling keeps ready node-exporter Pods on port
9100 and adds a `node` label, so each node is scraped separately. The OTLP
receiver listens on both 4317 and 4318; its output accepts **traces only**,
batches them, and exports them over insecure in-cluster gRPC to the existing
shop Jaeger. Metrics and traces follow separate pipelines. Changing this file
requires updating the manual ConfigMap and restarting the Pod, or rerendering
and applying Kustomize.

### [manifests/04-alloy/alloy.yaml](manifests/04-alloy/alloy.yaml)

```text
ServiceAccount --> Alloy Deployment --> config ConfigMap
                         |             -> writable WAL PVC
                         +--> Service: OTLP 4317/4318, UI 12345
```

The ServiceAccount is the identity used for Kubernetes discovery. The
Deployment runs one Alloy instance with a persistent 2 GiB write-ahead-log
directory, so queued remote-write data can survive a Pod restart. `Recreate`
avoids overlapping writers to its single `ReadWriteOnce` PVC during rollout.
The ConfigMap supplies the component configuration, and the Service provides
in-cluster endpoints. The readiness check only establishes that Alloy is
serving; inspect individual component health for scrape/export failures.

### [manifests/04-alloy/monitoring-rbac.yaml](manifests/04-alloy/monitoring-rbac.yaml)

```text
ServiceAccount observability-manual/manual-alloy
     └── RoleBinding in monitoring
             └── Role: get/list/watch monitoring Pods only
```

The Role grants only Pod read/discovery operations in `monitoring`; the
RoleBinding gives them to the Alloy ServiceAccount in the lab namespace.
It is a separate file because the main Kustomization targets
`observability-manual`, whereas this Role must remain in `monitoring`. Apply
it separately even when using Kustomize or GitOps, and remove only this named
Role/RoleBinding during cleanup. Discovery requires the existing monitoring
namespace and node-exporter Pods.

## Step 3.5: visualization

### [manifests/05-grafana/datasources.yaml](manifests/05-grafana/datasources.yaml)

```text
Grafana provisioning --> Prometheus-compatible data source --> Thanos Query
```

Grafana loads this as a provisioning file at startup. `uid` gives the data
source a stable identifier, `type: prometheus` uses the Prometheus-compatible
query API, and `url` points at the in-cluster query Service. `isDefault`
selects it in Explore. `editable: false` makes the file the source of truth
rather than UI edits. This file defines no dashboards or alerts.

### [manifests/05-grafana/grafana.yaml](manifests/05-grafana/grafana.yaml)

```text
Browser --port-forward--> Service --> Grafana Deployment
                                         ├--> data PVC
                                         ├--> datasource ConfigMap
                                         └--> admin password Secret
```

The Service exposes port 3000 only inside the cluster. A single Deployment
mounts the provisioned data source and a 2 GiB volume for Grafana state.
`Recreate` avoids two writers to that volume during rollout. The admin
password comes from a separately created Secret; Grafana initializes the
admin account on first startup and changing the Secret later does not reset
that existing account. The health endpoint is a readiness check, not a test
that Thanos has data.

## Step 3.7: automation

### [manifests/kustomization.yaml](manifests/kustomization.yaml)

```text
numbered workload YAML + three config files
                 |
             Kustomize
                 |
namespace + workloads + content-hashed ConfigMaps with updated references
```

`resources` lists only the core stack. `namespace` assigns its namespaced
resources to the lab namespace. `configMapGenerator` reads the three
configuration files and generates names containing a content hash; Kustomize
rewrites workload references accordingly, so a change rolls out the affected
workload when applied. The Secrets, bucket, monitoring RBAC, GitOps resources
and optional Kyverno policy are deliberately excluded. Rendering is safe to
inspect; applying changes cluster state. Old generated ConfigMaps are not
automatically pruned by `kubectl apply`.

For the Kyverno policy files and GitOps manifests, see
[Step 04 — Kyverno](../04-policy-kyverno/README.md) and
[Step 05 — GitOps (Argo CD & Flux)](../05-gitops-argocd-flux/README.md).

## Step 3.8: optional multi-workspace add-on

### [manifests/06-multi-workspace/](manifests/06-multi-workspace)

```text
workspace-team-a (Role-isolated Prometheus + Thanos Sidecar) ──┐
workspace-team-b (Role-isolated Prometheus + Thanos Sidecar) ──┼──> thanos-query-global
observability-manual (Platform Prometheus + Thanos Store) ────┘         │
                                                                 Grafana (per-team + global)
```

- [`workspaces.yaml`](manifests/06-multi-workspace/workspaces.yaml): creates two isolated team namespaces (`workspace-team-a`, `workspace-team-b`) with namespace-scoped `Role`/`RoleBinding` so each workspace Prometheus can only discover targets in its own namespace.
- [`prometheus-workspaces.yaml`](manifests/06-multi-workspace/prometheus-workspaces.yaml): runs a Prometheus + Thanos Sidecar per workspace with unique `external_labels` (`workspace: team-a` / `team-b`).
- [`thanos-query-multi-workspace.yaml`](manifests/06-multi-workspace/thanos-query-multi-workspace.yaml): runs `thanos-query-global` across all workspaces and provides a `grafana-workspace-datasources` ConfigMap separating global and per-team datasources.
- [`kustomization.yaml`](manifests/06-multi-workspace/kustomization.yaml): bundles the optional multi-workspace add-on independently from the core single-workspace stack.
