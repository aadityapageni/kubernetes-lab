# Step 07 — Self-Serving On-Prem Platform & Multi-Cluster Fleet (Rancher / Fleet)

This step brings all previous steps together into a **self-functioning,
self-serving on-prem Kubernetes platform** and provides a graduation roadmap
from a single cluster to multi-cluster fleet management with **Rancher** and
**Fleet**.

> **Note:** Rancher and Fleet are not installed automatically by this
> repository. Plan cluster capacity, RBAC, TLS, and controller ownership before
> adding another reconciler.

## How Steps 01–06 combine into a self-serving on-prem platform

| Platform Capability | Where it lives in this repo | What makes it self-serving |
|---|---|---|
| Bare-metal LB & L2/ARP | [`01-cluster-foundation/manifests/`](../01-cluster-foundation/manifests) | `CiliumLoadBalancerIPPool` + `CiliumL2AnnouncementPolicy` automatically assign & advertise LAN IPs |
| Replicated Storage & Snapshots | [`01-cluster-foundation/values/longhorn-values.yaml`](../01-cluster-foundation/values/longhorn-values.yaml) & [`longhorn-storageclass.yaml`](../01-cluster-foundation/manifests/longhorn-storageclass.yaml) | Dynamic replicated block/RWX volumes + automated daily snapshots |
| Internal PKI / HTTPS | [`01-cluster-foundation/manifests/cert-manager-issuers.yaml`](../01-cluster-foundation/manifests/cert-manager-issuers.yaml) | Automatic TLS certificate issuance & renewal for Gateways & Ingresses |
| Self-service Routing & Mesh | [`02-core-app/manifests/extras/gateway-api.yaml`](../02-core-app/manifests/extras/gateway-api.yaml) & [`istio-traffic.yaml`](../02-core-app/manifests/extras/istio-traffic.yaml) | Teams attach `HTTPRoute` or Istio `VirtualService` to shared platform Gateways |
| Zero-Trust & Resilience | [`02-core-app/manifests/extras/network-policy.yaml`](../02-core-app/manifests/extras/network-policy.yaml) & [`pdb.yaml`](../02-core-app/manifests/extras/pdb.yaml) | Default-deny pod networking + safe voluntary node drains |
| Multi-Workspace Monitoring | [`03-observability-manual/manifests/06-multi-workspace/`](../03-observability-manual/manifests/06-multi-workspace) & [`06-helm-packaging/manifests/prometheus-multi-workspace-monitors.yaml`](../06-helm-packaging/manifests/prometheus-multi-workspace-monitors.yaml) | Isolated team Prometheus workspaces federated into central Thanos Query & Grafana |
| Auto-Provisioned Guardrails | [`04-policy-kyverno/manifests/generate-namespace-defaults.yaml`](../04-policy-kyverno/manifests/generate-namespace-defaults.yaml) | Labeling a namespace `self-service=true` auto-generates Quota, LimitRange & default-deny NetworkPolicy |
| GitOps Onboarding & Secrets | [`05-gitops-argocd-flux/manifests/argocd-applicationset.yaml`](../05-gitops-argocd-flux/manifests/argocd-applicationset.yaml) & [`external-secrets.yaml`](../05-gitops-argocd-flux/manifests/external-secrets.yaml) | Git directories auto-onboard apps; Vault/OpenBao syncs secrets without plaintext in Git |
| Disaster Recovery | [`06-helm-packaging/values/velero-values.yaml`](../06-helm-packaging/values/velero-values.yaml) & [`velero-schedule.yaml`](../06-helm-packaging/manifests/velero-schedule.yaml) | Scheduled cluster + PV backups to on-prem S3 (RustFS/MinIO) |

## Target multi-cluster architecture

```mermaid
flowchart TB
    git[("Git Repo<br/>Kustomize / Helm Bundles")]
    subgraph mgmt["Management Cluster (Rancher + Fleet)"]
        ui["Rancher UI"]
        fleet["Fleet Controller<br/>(GitRepo -> Bundle -> BundleDeployment)"]
    end
    subgraph dev["Cluster: dev"]
        a1["fleet-agent"] --> ns1["observability + otel-shop"]
    end
    subgraph prod["Cluster: prod"]
        a2["fleet-agent"] --> ns2["observability + otel-shop"]
    end
    git --> fleet
    ui --> fleet
    fleet --> a1
    fleet --> a2
```

## Files in this step

| File | Purpose |
|---|---|
| [`manifests/fleet-gitrepo.yaml`](manifests/fleet-gitrepo.yaml) | Rancher Fleet `GitRepo` targeting `dev` and `prod` cluster label selectors |
| [`manifests/fleet.yaml`](manifests/fleet.yaml) | Example Fleet bundle descriptor with per-environment `targetCustomizations` |

## How Fleet maps to what you already built

| Single-cluster lab concept | Rancher / Fleet equivalent |
|---|---|
| `03-observability-manual/manifests/kustomization.yaml` | Fleet `Bundle` (`fleet.yaml` pointing to Kustomize or plain YAML) |
| `06-helm-packaging/charts/otel-shop/` + `values.yaml` | Fleet `Bundle` with `helm:` chart + per-cluster `targetCustomizations` |
| Argo CD `Application` / Flux `Kustomization` | Fleet `GitRepo` CRD + `ClusterGroup` label selectors |
| Manual secret creation (Step 03.1) | External Secrets Operator ([Step 05](../05-gitops-argocd-flux/manifests/external-secrets.yaml)) / SOPS / Sealed Secrets per cluster |
| Kyverno `ClusterPolicy` (Step 04) | Platform baseline `Bundle` deployed to all clusters first |

## Applying the Fleet example (on a Rancher management cluster)

```bash
# Replace REPLACE_OWNER/REPLACE_REPO in manifests/fleet-gitrepo.yaml first
kubectl apply -f 07-fleet-rancher-roadmap/manifests/fleet-gitrepo.yaml
kubectl -n fleet-default get gitrepo,bundle,bundledeployment
```

## Graduation checklist before adopting Rancher/Fleet

1. **Single owner per namespace:** Stop Argo CD or Flux reconciliation on any
   namespace before handing ownership to Fleet.
2. **Externalize secrets:** Replace manual `kubectl create secret` steps with
   External Secrets Operator (Step 05) or SOPS.
3. **Separate base from environment overlays:** Use `fleet.yaml`
   `targetCustomizations` for dev vs. prod retention, replicas, and domains.
4. **Harden observability:** Enable TLS on RustFS/Thanos/Grafana (using
   `cert-manager` from Step 01), schedule Velero backups (Step 06), add
   Alertmanager routing, and enforce Kyverno policies in `Enforce` mode.

## Standalone project

Looking for the self-hosted AI / RAG platform? It lives separately at
[`ai-rag-platform/`](../ai-rag-platform/README.md).
