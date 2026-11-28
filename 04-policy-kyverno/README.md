# Step 04 — Policy-as-Code with Kyverno

Kyverno is a Kubernetes-native policy engine that validates, mutates, and
generates resources via admission webhooks and background scans.

> **Cluster safety warning:** Kyverno installs **cluster-wide** CRDs and
> admission webhooks (fail-closed by default). If its webhook pods become
> unavailable and namespaces are not excluded, API requests can be blocked even
> for `Audit` policies. Only install Kyverno on a learning cluster after
> reviewing upstream compatibility, namespace exclusions, and recovery steps.

## Architecture

Editable draw.io source: [`../05-gitops-argocd-flux/diagrams/gitops-and-kyverno.drawio`](../05-gitops-argocd-flux/diagrams/gitops-and-kyverno.drawio).

```mermaid
flowchart LR
    user(["kubectl apply Pod"]) --> api["kube-apiserver"]
    api --> wh["Kyverno Admission Webhook"]
    wh --> rule{"ClusterPolicy:<br/>app label present?"}
    rule -- "Yes (kyverno-label-pass)" --> pass["Admitted + PolicyReport: pass"]
    rule -- "No (kyverno-label-fail)" --> audit["Audit mode: Admitted + PolicyReport: fail"]
    rule -. "If Enforce (later)" .-> block["Rejected at admission"]
```

## Files in this step

| File | Rule Type | Purpose |
|---|---|---|
| [`manifests/require-labels.yaml`](manifests/require-labels.yaml) | Validate (`Audit`) | `ClusterPolicy` requiring a non-empty `app` label on Pods in `observability-manual` |
| [`manifests/disallow-latest-tag.yaml`](manifests/disallow-latest-tag.yaml) | Validate (`Audit`) | `ClusterPolicy` flagging Pods using `:latest` image tags across app & team workspaces |
| [`manifests/require-resource-limits.yaml`](manifests/require-resource-limits.yaml) | Validate (`Audit`) | `ClusterPolicy` flagging containers missing CPU/memory requests or limits |
| [`manifests/generate-namespace-defaults.yaml`](manifests/generate-namespace-defaults.yaml) | Generate (`synchronize: true`) | **Self-service onboarding:** automatically creates `ResourceQuota`, `LimitRange`, and `default-deny-ingress` `NetworkPolicy` inside any namespace labeled `self-service: "true"` |
| [`manifests/test-pods.yaml`](manifests/test-pods.yaml) | Test Fixtures | Two minimal `pause` Pods (`kyverno-label-pass` with `app` label, `kyverno-label-fail` without) |

### File breakdown

- **[`manifests/require-labels.yaml`](manifests/require-labels.yaml)**:
  - `kind: ClusterPolicy` scoped to `observability-manual`; `validate.failureAction: Audit` logs violations into `PolicyReport` without blocking workloads.
- **[`manifests/disallow-latest-tag.yaml`](manifests/disallow-latest-tag.yaml)** & **[`manifests/require-resource-limits.yaml`](manifests/require-resource-limits.yaml)**:
  - On-prem platform hygiene policies covering `observability`, `observability-manual`, `workspace-team-a`, and `workspace-team-b` in `Audit` mode (promote to `Enforce` once PolicyReports are clean).
- **[`manifests/generate-namespace-defaults.yaml`](manifests/generate-namespace-defaults.yaml)**:
  - Turns namespace creation into a **self-serving platform feature**: create a namespace with `self-service: "true"` and Kyverno automatically populates its quota, default limits, and default-deny ingress policy — and keeps them synced (`synchronize: true`).
- **[`manifests/test-pods.yaml`](manifests/test-pods.yaml)**:
  - `kyverno-label-pass` carries `labels.app: kyverno-label-pass` → expected `pass`.
  - `kyverno-label-fail` omits `labels.app` → expected `fail` in `PolicyReport` (still admitted under `Audit`).

## 4.1 Install Kyverno (when ready)

Verify Kyverno's Kubernetes compatibility first
([Kyverno releases](https://kyverno.io/docs/installation/releases/)).

```bash
# Check if Kyverno is already installed
kubectl get namespace kyverno

# Upstream YAML install (pin a reviewed release)
KYVERNO_VERSION=v1.20.0
kubectl create -f "https://github.com/kyverno/kyverno/releases/download/${KYVERNO_VERSION}/install.yaml"
kubectl -n kyverno rollout status deployment/kyverno-admission-controller --timeout=5m
kubectl -n kyverno rollout status deployment/kyverno-reports-controller --timeout=5m
```

## 4.2 Apply the Audit policies and test Pods

Ensure the `observability-manual` namespace exists first (Step 03.1):

```bash
kubectl apply -f 04-policy-kyverno/manifests/require-labels.yaml
kubectl apply -f 04-policy-kyverno/manifests/disallow-latest-tag.yaml
kubectl apply -f 04-policy-kyverno/manifests/require-resource-limits.yaml
kubectl apply -f 04-policy-kyverno/manifests/test-pods.yaml

kubectl get clusterpolicy
kubectl -n observability-manual get pods kyverno-label-pass kyverno-label-fail
kubectl -n observability-manual get policyreport -o yaml
```

Wait briefly for the reports controller to reconcile, then confirm:
- Both Pods are running (Audit does not reject).
- `kyverno-label-pass` is recorded as `pass` for `require-app-label`.
- `kyverno-label-fail` is recorded as `fail`.

## 4.3 Test self-service namespace auto-provisioning

```bash
kubectl apply -f 04-policy-kyverno/manifests/generate-namespace-defaults.yaml

# Create any new team namespace labeled self-service=true
kubectl create namespace team-sandbox
kubectl label namespace team-sandbox self-service=true

# Verify Kyverno automatically generated quota, limits, and NetworkPolicy
kubectl get resourcequota,limitrange,networkpolicy -n team-sandbox
```

## 4.4 Cleanup

```bash
kubectl delete namespace team-sandbox --ignore-not-found
kubectl delete -f 04-policy-kyverno/manifests/test-pods.yaml
kubectl delete -f 04-policy-kyverno/manifests/generate-namespace-defaults.yaml
kubectl delete -f 04-policy-kyverno/manifests/require-resource-limits.yaml
kubectl delete -f 04-policy-kyverno/manifests/disallow-latest-tag.yaml
kubectl delete -f 04-policy-kyverno/manifests/require-labels.yaml
```

## Next step

Proceed to [Step 05 — GitOps with Argo CD and Flux CD](../05-gitops-argocd-flux/README.md).
