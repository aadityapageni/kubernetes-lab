# Kubernetes Learning Platform (CKA-Equivalent)

A structured, step-by-step Kubernetes learning platform built around a
four-service FastAPI application (`otel-shop`:
`frontend → checkout → inventory + payment`). Each numbered top-level folder
(`01` through `07`) builds on the previous step — starting with cluster
foundation, moving through core CKA workloads, manual observability (RustFS,
Prometheus, Thanos, Grafana Alloy, Grafana), policy-as-code (Kyverno), GitOps
(Argo CD and Flux CD), Helm packaging, and multi-cluster fleet graduation.

Two separate standalone projects live at the repository root — completely
independent of the numbered `01`–`07` track:
- [`cka-ckad-cks-study/`](cka-ckad-cks-study/README.md) — self-contained all-in-one **CKA / CKAD / CKS** exam study course
- [`ai-rag-platform/`](ai-rag-platform/README.md) — self-hosted **AI / RAG** stack (FastAPI + Qdrant + external Ollama on Proxmox)

> **Philosophy:** Learn every component manually with plain manifests first,
> understand how the pieces connect, then automate with Kustomize, GitOps, and
> Helm.

## Learning roadmap

```mermaid
flowchart LR
    s1["Step 01<br/>Cluster Foundation"] --> s2["Step 02<br/>Core App & CKA"]
    s2 --> s3["Step 03<br/>Manual Observability"]
    s3 --> s4["Step 04<br/>Kyverno Policy"]
    s4 --> s5["Step 05<br/>Argo CD / Flux"]
    s5 --> s6["Step 06<br/>Helm Packaging"]
    s6 --> s7["Step 07<br/>Rancher & Fleet"]
    exam["Standalone<br/>cka-ckad-cks-study/"]
    ai["Standalone<br/>ai-rag-platform/"]
    s1 -. storage only .-> ai
```

### Cumulative step-by-step track (`01` → `07`)

| Step | Folder | What you practice |
|---|---|---|
| **01** | [`01-cluster-foundation/`](01-cluster-foundation/README.md) | Control-plane health, `local-path` + **Longhorn** replicated storage, Cilium LB IP pool & L2 announcements, **cert-manager** internal PKI, namespace quotas/limits, Harbor CA trust |
| **02** | [`02-core-app/`](02-core-app/README.md) | `otel-shop` FastAPI app, base Kustomize manifests, Ingress, **Gateway API** (`Gateway`/`HTTPRoute`), **Istio** (`Gateway`/`VirtualService`/`DestinationRule`), NetworkPolicies, PVC/Job, CronJob, HPA/VPA, PDB, RBAC |
| **03** | [`03-observability-manual/`](03-observability-manual/README.md) | Manual RustFS (S3), Prometheus, Thanos (Sidecar/Store/Query/Compactor), Grafana Alloy, Grafana, Kustomize + **Multi-Workspace Prometheus & Thanos federation** + [file-by-file guide](03-observability-manual/FILE-GUIDE.md) |
| **04** | [`04-policy-kyverno/`](04-policy-kyverno/README.md) | Kyverno admission control (`require-labels`, `disallow-latest-tag`, `require-resource-limits`) + **self-service namespace auto-provisioning** (`generate-namespace-defaults`) |
| **05** | [`05-gitops-argocd-flux/`](05-gitops-argocd-flux/README.md) | GitOps reconciliation of Step 03 with Argo CD (`Application` + self-service `ApplicationSet`) or Flux CD + **External Secrets Operator** (Vault/OpenBao) |
| **06** | [`06-helm-packaging/`](06-helm-packaging/README.md) | `kube-prometheus-stack` + `otel-shop` Helm chart + multi-workspace `ServiceMonitor`/`PrometheusRule` + **Velero** on-prem S3 backups |
| **07** | [`07-fleet-rancher-roadmap/`](07-fleet-rancher-roadmap/README.md) | Self-serving on-prem platform blueprint + multi-cluster **Rancher & Fleet** (`GitRepo`, `fleet.yaml`) |

### Independent standalone projects (separate from `01` → `07`)

| Project | Folder | What it includes |
|---|---|---|
| **CKA / CKAD / CKS Study Course** | [`cka-ckad-cks-study/`](cka-ckad-cks-study/README.md) | Unified 12-step all-in-one exam mastery course (`01` → `12`): aligned to K8s v1.37 official CKA/CKAD/CKS curricula, standalone practice manifests, scripts, troubleshooting trees & 20-task timed mock exam + solutions |
| **AI / RAG Platform** | [`ai-rag-platform/`](ai-rag-platform/README.md) | Self-hosted FastAPI RAG API + Qdrant + external Ollama GPU host + optional Open WebUI (staged `01-base` → `05-open-webui`, own `app/` and `scripts/`) |

## Architecture diagrams (draw.io + MCP)

Editable native draw.io diagrams live alongside the areas they describe:
- [`docs/diagrams/platform-roadmap.drawio`](docs/diagrams/platform-roadmap.drawio) — full Step 01 → Step 07 progression + standalone AI/RAG
- [`03-observability-manual/diagrams/observability-architecture.drawio`](03-observability-manual/diagrams/observability-architecture.drawio) — Step 03 RustFS / Prometheus / Thanos / Alloy / Grafana / Jaeger topology
- [`05-gitops-argocd-flux/diagrams/gitops-and-kyverno.drawio`](05-gitops-argocd-flux/diagrams/gitops-and-kyverno.drawio) — Steps 04 & 05 GitOps + Kyverno admission flow

Workspace MCP configuration for draw.io is provided in [`.vscode/mcp.json`](.vscode/mcp.json)
(`@drawio/mcp`). Start and trust the `drawio` server in VS Code to open or edit
diagrams directly from Copilot Chat.

## Repository layout

```text
kubernetes-lab/
├── 01-cluster-foundation/        # Step 01: manifests/ (local-path, Longhorn, Cilium LB/L2, cert-manager, quotas), values/, scripts/
├── 02-core-app/                  # Step 02: app/ (otel-shop), manifests/{base,extras}/ (Gateway API, Istio, NetPol, PDB, CronJob), scripts/deploy.sh
├── 03-observability-manual/      # Step 03: manifests/{01..05,06-multi-workspace,kustomization.yaml}, diagrams/, FILE-GUIDE.md
├── 04-policy-kyverno/            # Step 04: manifests/ (labels, latest-tag, limits, self-service namespace generator)
├── 05-gitops-argocd-flux/        # Step 05: manifests/ (Argo CD, ApplicationSet, Flux, External Secrets), diagrams/
├── 06-helm-packaging/            # Step 06: charts/otel-shop/, values/ (monitoring, Velero), manifests/ (monitors, backup schedule), scripts/
├── 07-fleet-rancher-roadmap/     # Step 07: self-serving platform blueprint + manifests/ (Fleet GitRepo & fleet.yaml)
├── cka-ckad-cks-study/           # Standalone: unified 12-step all-in-one CKA/CKAD/CKS mastery course (01..12 + mock exam)
├── ai-rag-platform/              # Standalone: independent AI/RAG platform (app/, manifests/{01..05}/, scripts/)
├── docs/                         # Deep-dive guides (KUBERNETES_UNIVERSE, OBSERVABILITY, OPERATIONS) + roadmap diagram
├── scripts/                      # Repo-wide validation (check_manifests.py)
└── .vscode/mcp.json              # draw.io MCP server configuration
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
pip install -r 02-core-app/app/requirements-dev.txt
PYTHONPATH=02-core-app/app pytest -q 02-core-app/app/tests
ruff check 02-core-app/app
kubectl kustomize 02-core-app/manifests/base > /tmp/otel-rendered.yaml
python scripts/check_manifests.py
```

Build and publish the image to a registry the cluster can pull from:

```bash
podman build -t registry.example.com/otel-shop:1.0.0 02-core-app/app
podman push registry.example.com/otel-shop:1.0.0
```

Resolve the pushed image digest, then deploy the immutable image reference:

```bash
bash 02-core-app/scripts/deploy.sh 'registry.example.com/otel-shop@sha256:<64-character-digest>'
```

The deployment script applies the namespace and manifests, then waits for all six deployments. It does not install cluster infrastructure. The Cilium address pool and local-path provisioner manifests in `01-cluster-foundation/manifests/` are optional, cluster-specific examples.

## CI/CD

Pull requests run dependency resolution, Ruff, tests, manifest rendering, repository manifest validation, a Trivy configuration scan, and a container build. Pushes to `main` and manual dispatches also publish the image to GHCR with a commit SHA tag and scan it with Trivy. Deployment runs only when the repository variable `DEPLOY_ENABLED` is `true` and the `production` environment has a `KUBECONFIG_B64` secret. The deployment uses the pushed image digest. See [operations guide](docs/OPERATIONS.md) for setup, rollback, security boundaries, and troubleshooting.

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

The app can also be deployed with the Helm chart in `06-helm-packaging/charts/otel-shop`. The chart
includes the four services, OpenTelemetry Collector, Jaeger, a Prometheus
`ServiceMonitor`, alert rules, and a Grafana dashboard.

```bash
# Metrics, dashboards, and alerting
helm upgrade --install monitoring \
  oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace \
  --version 92.17.1 \
  -f 06-helm-packaging/values/kube-prometheus-stack-values.yaml

# App, collector, and Jaeger
helm upgrade --install otel-shop 06-helm-packaging/charts/otel-shop \
  -n otel-shop --create-namespace
```

If the app Pods fail with `x509: certificate signed by unknown authority`, the
nodes' containerd does not trust the Harbor CA. Run
`01-cluster-foundation/scripts/trust-harbor-ca.sh` on every node.

See the [observability guide](docs/OBSERVABILITY.md) for the full walkthrough,
PromQL examples, dashboards, traces, alerts, and troubleshooting.

## Scope

This is a deployable lab, not a production observability backend. Jaeger uses memory storage, so traces vanish on restart. For a production system, choose durable supported storage, retention, authentication and TLS, backup, and a highly available backend before exposing it to users.
