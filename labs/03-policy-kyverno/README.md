# Step 3 — Policy-as-Code with Kyverno

Kyverno is a Kubernetes-native policy engine that validates, mutates, and
generates resources via admission webhooks and background scans.

> **Cluster safety warning:** Kyverno installs **cluster-wide** CRDs and
> admission webhooks (fail-closed by default). If its webhook pods become
> unavailable and namespaces are not excluded, API requests can be blocked even
> for `Audit` policies. Only install Kyverno on a learning cluster after
> reviewing upstream compatibility, namespace exclusions, and recovery steps.

## Architecture

Editable draw.io source: [`../../diagrams/gitops-and-kyverno.drawio`](../../diagrams/gitops-and-kyverno.drawio).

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

| File | Purpose |
|---|---|
| [`require-labels.yaml`](require-labels.yaml) | `ClusterPolicy` scoped to `Pod`s in `observability-manual`; requires a non-empty `app` label in `Audit` mode |
| [`test-pods.yaml`](test-pods.yaml) | Two minimal `pause` Pods (`kyverno-label-pass` with `app` label, `kyverno-label-fail` without) |

### File breakdown

- **[`require-labels.yaml`](require-labels.yaml)**:
  - `kind: ClusterPolicy` (cluster-scoped) with `match.any[].resources.namespaces: [observability-manual]` so it only evaluates the manual observability namespace.
  - `background: true` scans existing Pods in addition to new admission requests.
  - `validate.failureAction: Audit` logs violations into `PolicyReport` objects without blocking workloads.
  - `pattern.metadata.labels.app: "?*"` requires at least one character in the `app` label.
- **[`test-pods.yaml`](test-pods.yaml)**:
  - `kyverno-label-pass` carries `labels.app: kyverno-label-pass` → expected `pass`.
  - `kyverno-label-fail` omits `labels.app` → expected `fail` in `PolicyReport` (still admitted under `Audit`).

## 3.1 Install Kyverno (when ready)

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

## 3.2 Apply the Audit policy and test Pods

Ensure the `observability-manual` namespace exists first (Step 2.0):

```bash
kubectl apply -f labs/03-policy-kyverno/require-labels.yaml
kubectl apply -f labs/03-policy-kyverno/test-pods.yaml

kubectl get clusterpolicy manual-observability-require-app-label
kubectl -n observability-manual get pods kyverno-label-pass kyverno-label-fail
kubectl -n observability-manual get policyreport -o yaml
```

Wait briefly for the reports controller to reconcile, then confirm:
- Both Pods are running (Audit does not reject).
- `kyverno-label-pass` is recorded as `pass`.
- `kyverno-label-fail` is recorded as `fail`.

## 3.3 Cleanup

```bash
kubectl delete -f labs/03-policy-kyverno/test-pods.yaml
kubectl delete -f labs/03-policy-kyverno/require-labels.yaml
```

## Next step

Proceed to [Step 4 — GitOps with Argo CD and Flux CD](../04-gitops-argocd-flux/README.md).
