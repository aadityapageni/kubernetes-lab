# Step 07 — Packaging & Extensibility: Helm, Kustomize, CRDs, Operators & CEL Admission

**Applies to:** `CKA` (Cluster Architecture 25% — Helm, Kustomize, CRDs & Operators) · `CKAD` (Deployment 20% + Config/CRDs 25%) · `CKS` (Admission Control & Policy)

Modern Kubernetes exams test packaging and extensibility directly: installing
and upgrading charts with Helm v3, patching manifests with Kustomize,
inspecting CRDs/Operators, and writing native CEL `ValidatingAdmissionPolicy`
rules.

---

## 7.1 Helm v3 Exam Mastery

Allowed docs on CKA & CKAD: `https://helm.sh/docs/`

```bash
# Repositories & discovery
helm repo add bitnami https://charts.bitnami.com/bitnami
helm repo update
helm search repo nginx --versions

# Inspect chart defaults BEFORE installing
helm show values bitnami/nginx > /tmp/nginx-values.yaml

# Dry-run render locally without touching the cluster
helm template my-web bitnami/nginx -n exam-pkg -f /tmp/nginx-values.yaml --set replicaCount=2

# Install or upgrade idempotently
helm upgrade --install my-web bitnami/nginx \
  -n exam-pkg --create-namespace \
  --version 18.2.0 \
  -f /tmp/nginx-values.yaml \
  --set service.type=ClusterIP

# Lifecycle inspection & rollback (including pending/failed releases with -a!)
helm list -A -a
helm get values my-web -n exam-pkg
helm history my-web -n exam-pkg
helm rollback my-web 1 -n exam-pkg
helm uninstall my-web -n exam-pkg
```

> **Exam gotcha:** Always pass `-A` or `-n <namespace>` to `helm list` — Helm
> releases are **namespace-scoped**! Add `-a` (`--all`) to see `pending-install`
> or `failed` releases that need cleanup.

---

## 7.2 Kustomize Mastery (Built into `kubectl`)

Kustomize builds template-free YAML overlays via `kustomization.yaml`:

```bash
kubectl kustomize cka-ckad-cks-study/07-packaging-and-extensibility/manifests
kubectl apply -k cka-ckad-cks-study/07-packaging-and-extensibility/manifests
kubectl delete -k cka-ckad-cks-study/07-packaging-and-extensibility/manifests
```

Core `kustomization.yaml` directives to know cold:
- `resources:` — base manifests or parent directories (`../base`)
- `namespace:` — overrides namespace on all namespaced objects
- `namePrefix:` / `nameSuffix:` — prefixes/suffixes all resource names
- `labels:` — injects common labels (and optionally selectors)
- `images:` — swaps `newName`, `newTag`, or `digest` cleanly
- `configMapGenerator:` / `secretGenerator:` — generates content-hashed ConfigMaps/Secrets so config edits trigger automatic Deployment rollouts!
- `patches:` — strategic merge patch OR JSON 6902 patch (`op: replace|add|remove`, `path: ...`, `value: ...`)

See [`manifests/kustomization.yaml`](manifests/kustomization.yaml) and [`manifests/base-app.yaml`](manifests/base-app.yaml).

---

## 7.3 CRDs & Operators

- A **CustomResourceDefinition (CRD)** extends the Kubernetes API with a new `apiVersion` + `kind` stored in `etcd`.
- An **Operator** = **CRD(s) + Custom Controller** running a reconciliation loop (watching desired state on CRs and driving cluster state to match — e.g. `cert-manager`, `Prometheus Operator`, `Kyverno`, `Argo CD`).

```bash
# Discover installed CRDs and inspect their schema
kubectl get crd
kubectl get crd <crd-name> -o yaml
kubectl api-resources --api-group=<group>
kubectl explain <custom-kind>.spec --recursive
```

---

## 7.4 Native CEL Admission Control (`ValidatingAdmissionPolicy`)

Built into Kubernetes (`admissionregistration.k8s.io/v1`, GA since K8s 1.30) —
validates resources directly inside `kube-apiserver` using **CEL expressions**
without deploying any external webhook!

See [`manifests/validating-admission-policy.yaml`](manifests/validating-admission-policy.yaml), which enforces:
- No `:latest` image tags
- `replicas <= 5` on Deployments inside namespaces labeled `policy: cel-demo`

```bash
kubectl apply -f cka-ckad-cks-study/07-packaging-and-extensibility/manifests/validating-admission-policy.yaml
kubectl get validatingadmissionpolicy,validatingadmissionpolicybinding
```

---

## Step 07 Practice Drill

```bash
# 1. Render and inspect the Kustomize bundle (notice image override, namespace, and hashed ConfigMap!)
kubectl kustomize cka-ckad-cks-study/07-packaging-and-extensibility/manifests

# 2. Apply & verify
kubectl apply -k cka-ckad-cks-study/07-packaging-and-extensibility/manifests
kubectl get all,cm -n exam-pkg

# 3. Cleanup
kubectl delete -k cka-ckad-cks-study/07-packaging-and-extensibility/manifests
kubectl delete namespace exam-pkg --ignore-not-found
```

---

**Next step:** [Step 08 — AuthN/AuthZ, RBAC, ServiceAccounts, CIS Hardening, AppArmor & Seccomp](../08-authn-authz-and-cluster-hardening/README.md)
