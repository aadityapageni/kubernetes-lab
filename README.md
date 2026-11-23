# Kubernetes Learning Platform (CKA-Equivalent)

A structured, hands-on Kubernetes learning platform built around a four-service
FastAPI application (`otel-shop`: `frontend → checkout → inventory + payment`).
It starts with cluster fundamentals and plain Kubernetes YAML, progresses
through manual observability (RustFS, Prometheus, Thanos, Grafana Alloy,
Grafana), policy-as-code (Kyverno), GitOps (Argo CD and Flux CD), and Helm
packaging, and ends with multi-cluster (Rancher/Fleet) and AI/RAG roadmaps.

> **Philosophy:** Learn every component manually with plain manifests first,
> understand how the pieces connect, then automate with Kustomize, GitOps, and
> Helm.

## Learning roadmap

```mermaid
flowchart LR
    s0["Step 0<br/>Cluster Foundation"] --> s1["Step 1<br/>Core CKA"]
    s1 --> s2["Step 2<br/>Manual Observability"]
    s2 --> s3["Step 3<br/>Kyverno Policy"]
    s3 --> s4["Step 4<br/>Argo CD / Flux"]
    s4 --> s5["Step 5<br/>Helm Packaging"]
    s5 --> s6["Step 6<br/>Rancher & Fleet"]
    s6 -. bonus .-> s7["Step 7<br/>AI / RAG Lab"]
```

| Step | Lab | What you practice |
|---|---|---|
| **0** | [`labs/00-cluster-foundation/`](labs/00-cluster-foundation/README.md) | Control-plane health, `local-path` StorageClass, Cilium LB IP pool, Harbor CA trust on `containerd` |
| **1** | [`labs/01-workloads-networking-storage/`](labs/01-workloads-networking-storage/README.md) | Core CKA: Deployments, Probes, ConfigMaps/Secrets, Ingress, PVC/Job, HPA/VPA, least-privilege RBAC |
| **2** | [`labs/02-observability-manual/`](labs/02-observability-manual/README.md) | Manual RustFS (S3), Prometheus, Thanos (Sidecar/Store/Query/Compactor), Grafana Alloy (metrics + traces), Grafana, Kustomize + [file-by-file guide](labs/02-observability-manual/FILE-GUIDE.md) |
| **3** | [`labs/03-policy-kyverno/`](labs/03-policy-kyverno/README.md) | Kyverno admission control, `ClusterPolicy` in `Audit` mode, `PolicyReport` inspection |
| **4** | [`labs/04-gitops-argocd-flux/`](labs/04-gitops-argocd-flux/README.md) | GitOps reconciliation of Step 2 with either Argo CD or Flux CD |
| **5** | [`labs/05-helm-packaging/`](labs/05-helm-packaging/README.md) | `kube-prometheus-stack` + `charts/otel-shop` Helm automation |
| **6** | [`labs/06-fleet-rancher-roadmap/`](labs/06-fleet-rancher-roadmap/README.md) | Mature multi-cluster management roadmap with Rancher & Fleet UI |
| **7** | [`labs/07-ai-rag-platform/`](labs/07-ai-rag-platform/README.md) | Bonus: self-hosted FastAPI RAG + Qdrant + external Ollama |

## Architecture diagrams (draw.io + MCP)

Editable native draw.io diagrams live in [`diagrams/`](diagrams):
- [`diagrams/platform-roadmap.drawio`](diagrams/platform-roadmap.drawio) — full Step 0 → Step 7 progression
- [`diagrams/observability-architecture.drawio`](diagrams/observability-architecture.drawio) — Step 2 RustFS / Prometheus / Thanos / Alloy / Grafana / Jaeger topology
- [`diagrams/gitops-and-kyverno.drawio`](diagrams/gitops-and-kyverno.drawio) — Step 3 & 4 GitOps + Kyverno admission flow

Workspace MCP configuration for draw.io is provided in [`.vscode/mcp.json`](.vscode/mcp.json)
(`@drawio/mcp`). Start and trust the `drawio` server in VS Code to open or edit
diagrams directly from Copilot Chat.

## Repository layout

```text
kubernetes-lab/
├── app/                   # 4-service FastAPI demo app (otel-shop) + tests + Dockerfile
├── k8s/                   # Base Kustomize app manifests (used by CI/CD & Step 1)
├── charts/otel-shop/      # Helm chart for otel-shop (used in Step 5)
├── diagrams/              # Editable .drawio architecture diagrams
├── docs/                  # Deep-dive guides (KUBERNETES_UNIVERSE, OBSERVABILITY, OPERATIONS)
├── labs/                  # Numbered step-by-step labs (00 through 07)
├── scripts/               # deploy.sh and check_manifests.py
└── .vscode/mcp.json       # draw.io MCP server configuration
```

## Reference documentation

- [8-area, 24-concept CKA checklist](docs/KUBERNETES_UNIVERSE.md)
- [Observability walkthrough, PromQL & troubleshooting](docs/OBSERVABILITY.md)
- [CI/CD operations, rollback & security boundaries](docs/OPERATIONS.md)

## Quick start

Prerequisites: Python 3.12, Docker or Podman, a Kubernetes cluster, and `kubectl` with access to that cluster.

```bash
python3.12 -m venv .venv
. .venv/bin/activate
pip install -r app/requirements-dev.txt
PYTHONPATH=app pytest -q app/tests
ruff check app
kubectl kustomize k8s > /tmp/otel-rendered.yaml
python scripts/check_manifests.py
```

Build and publish the image to a registry the cluster can pull from:

```bash
podman build -t registry.example.com/otel-shop:1.0.0 app
podman push registry.example.com/otel-shop:1.0.0
```

Resolve the pushed image digest, then deploy the immutable image reference:

```bash
bash scripts/deploy.sh 'registry.example.com/otel-shop@sha256:<64-character-digest>'
```

The deployment script applies the namespace and manifests, then waits for all six deployments. It does not install cluster infrastructure. The Cilium address pool and local-path provisioner manifests in `labs/00-cluster-foundation/` are optional, cluster-specific examples.

## CI/CD

Pull requests run dependency resolution, Ruff, tests, manifest rendering, optional lab validation, a Trivy configuration scan, and a container build. Pushes to `main` and manual dispatches also publish the image to GHCR with a commit SHA tag and scan it with Trivy. Deployment runs only when the repository variable `DEPLOY_ENABLED` is `true` and the `production` environment has a `KUBECONFIG_B64` secret. The deployment uses the pushed image digest. See [operations guide](docs/OPERATIONS.md) for setup, rollback, security boundaries, and troubleshooting.

## Generate traces

```bash
kubectl port-forward -n observability svc/frontend 8080:8080
curl http://localhost:8080/
curl -i 'http://localhost:8080/?fail=payment'
curl 'http://localhost:8080/?slow=payment'
```

In another terminal:

```bash
kubectl port-forward -n observability svc/jaeger 16686:16686
```

Open <http://localhost:16686>, select `frontend`, and search for traces. The failure request returns an error; the slow request adds about 1.5 seconds to payment.

## Helm and observability stack

The app can also be deployed with the Helm chart in `charts/otel-shop`. The chart
includes the four services, OpenTelemetry Collector, Jaeger, a Prometheus
`ServiceMonitor`, alert rules, and a Grafana dashboard.

```bash
# Metrics, dashboards, and alerting
helm upgrade --install monitoring \
  oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace \
  --version 92.17.1 \
  -f labs/05-helm-packaging/kube-prometheus-stack-values.yaml

# App, collector, and Jaeger
helm upgrade --install otel-shop charts/otel-shop \
  -n otel-shop --create-namespace
```

If the app Pods fail with `x509: certificate signed by unknown authority`, the
nodes' containerd does not trust the Harbor CA. Run
`labs/00-cluster-foundation/trust-harbor-ca.sh` on every node.

See the [observability guide](docs/OBSERVABILITY.md) for the full walkthrough,
PromQL examples, dashboards, traces, alerts, and troubleshooting.

## Scope

This is a deployable lab, not a production observability backend. Jaeger uses memory storage, so traces vanish on restart. For a production system, choose durable supported storage, retention, authentication and TLS, backup, and a highly available backend before exposing it to users.
