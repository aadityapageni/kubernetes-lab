# Step 05 — GitOps Automation: Argo CD vs Flux CD

Once you understand the plain manifests and Kustomize build in
[Step 03](../03-observability-manual/README.md), move from imperative
`kubectl apply` to declarative GitOps reconciliation.

> **Important:** Choose **either** Argo CD **or** Flux CD to manage
> `03-observability-manual/manifests` — never let two GitOps controllers reconcile
> the same namespace simultaneously.

## Architecture

Editable draw.io source: [`diagrams/gitops-and-kyverno.drawio`](diagrams/gitops-and-kyverno.drawio).

```mermaid
flowchart LR
    git[("Git Repo<br/>03-observability-manual/manifests/")]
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
| [`manifests/argocd-application.yaml`](manifests/argocd-application.yaml) | Argo CD `Application` targeting `03-observability-manual/manifests` with manual sync |
| [`manifests/argocd-applicationset.yaml`](manifests/argocd-applicationset.yaml) | Self-service Argo CD `ApplicationSet` (Git directory generator) for multi-addon/multi-team onboarding |
| [`manifests/flux.yaml`](manifests/flux.yaml) | Flux `GitRepository` + `Kustomization` targeting `./03-observability-manual/manifests`, starting suspended with `prune: false` |
| [`manifests/external-secrets.yaml`](manifests/external-secrets.yaml) | External Secrets Operator `SecretStore` (Vault/OpenBao) + `ExternalSecret` for GitOps-safe secrets |
| [`diagrams/gitops-and-kyverno.drawio`](diagrams/gitops-and-kyverno.drawio) | Editable draw.io diagram of Steps 04 & 05 |

### Prerequisites (not stored in Git)

Both GitOps examples intentionally exclude plaintext credentials, the RustFS
bucket, and the cross-namespace `monitoring` Role/RoleBinding:
1. Create the Secrets and RustFS `thanos` bucket (Step 03.1 & 03.2).
2. Apply [`03-observability-manual/manifests/04-alloy/monitoring-rbac.yaml`](../03-observability-manual/manifests/04-alloy/monitoring-rbac.yaml).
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

# 4. After updating repoURL/targetRevision in manifests/argocd-application.yaml:
kubectl apply -f 05-gitops-argocd-flux/manifests/argocd-application.yaml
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

# 3. After updating url/branch in manifests/flux.yaml:
kubectl apply -f 05-gitops-argocd-flux/manifests/flux.yaml

# 4. Resume when ready to reconcile
flux resume kustomization observability-manual -n flux-system
flux get sources git -n flux-system
flux get kustomizations -n flux-system
```

Suspend again before switching controllers:

```bash
flux suspend kustomization observability-manual -n flux-system
```

## Option C — Self-service onboarding (`argocd-applicationset.yaml`)

Instead of writing a separate `Application` YAML for every team or platform
component, an `ApplicationSet` watches Git directories and generates
`Application` objects automatically:

```bash
# After replacing REPLACE_OWNER/REPLACE_REPO in manifests/argocd-applicationset.yaml:
kubectl apply -f 05-gitops-argocd-flux/manifests/argocd-applicationset.yaml
kubectl get applicationset,application -n argocd
```

## GitOps-safe Secrets (`external-secrets.yaml`)

Never commit plaintext Kubernetes `Secret`s into Git. For a self-hosted on-prem
cluster, pair GitOps with **External Secrets Operator (ESO)** backed by
HashiCorp Vault / OpenBao (or use **Bitnami Sealed Secrets** / **Mozilla SOPS**
if you prefer encrypted secrets in Git):

```bash
# 1. Install External Secrets Operator
helm repo add external-secrets https://charts.external-secrets.io
helm repo update
helm upgrade --install external-secrets external-secrets/external-secrets \
  -n external-secrets --create-namespace --set installCRDs=true

# 2. Review and adapt manifests/external-secrets.yaml for your Vault/OpenBao endpoint
kubectl apply -f 05-gitops-argocd-flux/manifests/external-secrets.yaml
kubectl get secretstore,externalsecret -n observability
```

## Next step

Proceed to [Step 06 — Helm Packaging & kube-prometheus-stack](../06-helm-packaging/README.md).
