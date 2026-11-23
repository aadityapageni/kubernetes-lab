# Step 6 — Mature Multi-Cluster GitOps: Rancher & Fleet UI (Roadmap)

This step is a **conceptual roadmap** for graduating from a single-cluster
GitOps setup (Step 4) and Helm charts (Step 5) to multi-cluster fleet
management with **Rancher** and **Fleet**.

> **Note:** Rancher and Fleet are not installed or configured in this
> repository. Plan cluster capacity, RBAC, TLS, and controller ownership before
> adding another reconciler.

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

## How Fleet maps to what you already built

| Single-cluster lab concept | Rancher / Fleet equivalent |
|---|---|
| `labs/02-observability-manual/kustomization.yaml` | Fleet `Bundle` (`fleet.yaml` pointing to Kustomize or plain YAML) |
| `charts/otel-shop/` + `values.yaml` | Fleet `Bundle` with `helm:` chart + per-cluster `targetCustomizations` |
| Argo CD `Application` / Flux `Kustomization` | Fleet `GitRepo` CRD + `ClusterGroup` label selectors |
| Manual secret creation (Step 2.0) | External Secrets Operator / SOPS / Sealed Secrets per cluster |
| Kyverno `ClusterPolicy` (Step 3) | Platform baseline `Bundle` deployed to all clusters first |

## Graduation checklist before adopting Rancher/Fleet

1. **Single owner per namespace:** Stop Argo CD or Flux reconciliation on any
   namespace before handing ownership to Fleet.
2. **Externalize secrets:** Replace manual `kubectl create secret` steps with
   External Secrets Operator or SOPS.
3. **Separate base from environment overlays:** Use `fleet.yaml`
   `targetCustomizations` for dev vs. prod retention, replicas, and domains.
4. **Harden observability:** Enable TLS on RustFS/Thanos/Grafana, configure
   remote backups, add Alertmanager routing, and set CPU/memory requests and
   limits on every container.

## Bonus step

Explore [Step 7 — Self-Hosted AI / RAG Platform on Kubernetes](../07-ai-rag-platform/README.md).
