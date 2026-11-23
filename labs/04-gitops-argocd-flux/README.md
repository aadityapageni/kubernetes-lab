# Step 4 — GitOps Automation: Argo CD vs Flux CD

Once you understand the plain manifests and Kustomize build in
[Step 2](../02-observability-manual/README.md), move from imperative
`kubectl apply` to declarative GitOps reconciliation.

> **Important:** Choose **either** Argo CD **or** Flux CD to manage
> `labs/02-observability-manual` — never let two GitOps controllers reconcile
> the same namespace simultaneously.

## Architecture

Editable draw.io source: [`../../diagrams/gitops-and-kyverno.drawio`](../../diagrams/gitops-and-kyverno.drawio).

```mermaid
flowchart LR
    git[("Git Repo<br/>labs/02-observability-manual/")]
    subgraph optA["Option A: Argo CD"]
        argo["Argo CD Application<br/>(manual sync, no auto-prune)"]
    end
    subgraph optB["Option B: Flux CD"]
        gr["GitRepository (poll 1m)"] --> fk["Flux Kustomization<br/>(suspend: true, prune: false)"]
    end
    git --> argo
    git --> gr
    argo -. reconcile .-> ns["Namespace: observability-manual"]
    fk -. reconcile .-> ns
```

## Files in this step

| File | Purpose |
|---|---|
| [`argocd-application.yaml`](argocd-application.yaml) | Argo CD `Application` targeting `labs/02-observability-manual` with manual sync |
| [`flux.yaml`](flux.yaml) | Flux `GitRepository` + `Kustomization` targeting `./labs/02-observability-manual`, starting suspended with `prune: false` |

### Prerequisites (not stored in Git)

Both GitOps examples intentionally exclude plaintext credentials, the RustFS
bucket, and the cross-namespace `monitoring` Role/RoleBinding:
1. Create the Secrets and RustFS `thanos` bucket (Step 2.0 & 2.1).
2. Apply [`labs/02-observability-manual/03-alloy/monitoring-rbac.yaml`](../02-observability-manual/03-alloy/monitoring-rbac.yaml).
3. Push this repository to a Git remote reachable by your controller and replace
   `REPLACE_OWNER/REPLACE_REPO` in the manifest you choose.

## Option A — Argo CD

```bash
# 1. Check if Argo CD is installed
kubectl get namespace argocd

# 2. Fresh install (choose a reviewed pinned release, e.g. v3.2.0)
ARGOCD_VERSION=v3.2.0
kubectl create namespace argocd
kubectl apply --server-side -n argocd \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
kubectl -n argocd rollout status deployment/argocd-server --timeout=5m

# 3. Open the UI locally (self-signed cert)
kubectl -n argocd port-forward svc/argocd-server 8081:443

# 4. After updating repoURL/targetRevision in argocd-application.yaml:
kubectl apply -f labs/04-gitops-argocd-flux/argocd-application.yaml
```

In the Argo CD UI (`https://localhost:8081`), inspect the resource tree and diff
for `observability-manual`, then click **Sync**. Next, edit a non-sensitive
config in Git, push it, refresh in Argo CD, and observe drift detection before
syncing.

## Option B — Flux CD

```bash
# 1. Check prerequisites and existing Flux install
flux check --pre
kubectl get namespace flux-system

# 2. Development install (does not write to Git)
flux install
flux check

# 3. After updating url/branch in flux.yaml:
kubectl apply -f labs/04-gitops-argocd-flux/flux.yaml

# 4. Resume when ready to reconcile
flux resume kustomization observability-manual -n flux-system
flux get sources git -n flux-system
flux get kustomizations -n flux-system
```

Suspend again before switching controllers:

```bash
flux suspend kustomization observability-manual -n flux-system
```

## Next step

Proceed to [Step 5 — Helm Packaging & kube-prometheus-stack](../05-helm-packaging/README.md).
