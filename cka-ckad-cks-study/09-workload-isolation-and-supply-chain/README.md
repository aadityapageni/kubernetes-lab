# Step 09 — Workload Isolation, Pod Security Admission, Sandboxing & Supply Chain Security

**Applies to:** `CKS` (Minimize Microservice Vulnerabilities 20% + Supply Chain Security 20% = **40% of CKS!**) · `CKAD` (SecurityContexts & Capabilities)

Master Pod Security Standards/Admission (`restricted`), Linux capabilities,
sandboxed container runtimes (`RuntimeClass` gVisor/Kata), minimal base images,
SBOM generation (`bom` / Trivy), static analysis (`Kubesec`, `KubeLinter`,
`Trivy`), image digests/signing, and `ImagePolicyWebhook` admission control.

---

## 9.1 Pod Security Standards (PSS) & Pod Security Admission (PSA)

Built-in Kubernetes admission controller (replaced deprecated `PodSecurityPolicy`).
Applied via **namespace labels** with 3 modes (`enforce`, `audit`, `warn`) and 3
profiles (`privileged`, `baseline`, `restricted`):

```bash
kubectl label namespace exam-cks \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/enforce-version=latest \
  pod-security.kubernetes.io/audit=restricted \
  pod-security.kubernetes.io/warn=restricted \
  --overwrite
```

### Exact 5-item checklist to pass `restricted` PSA (memorize!)
1. **Pod or container:** `securityContext.runAsNonRoot: true` (and non-zero `runAsUser` if image defaults to root)
2. **Every container & initContainer:** `securityContext.allowPrivilegeEscalation: false`
3. **Every container & initContainer:** `securityContext.capabilities.drop: ["ALL"]` (only `NET_BIND_SERVICE` may be added back!)
4. **Pod or container:** `securityContext.seccompProfile.type: RuntimeDefault` (or `Localhost`)
5. **Forbidden:** `privileged: true`, `hostNetwork`, `hostPID`, `hostIPC`, `hostPath` volumes, unsafe `sysctls`.

> **Tip:** To check why a namespace violates `restricted` BEFORE enforcing:
> `kubectl label --dry-run=server -o yaml ns <ns> pod-security.kubernetes.io/enforce=restricted`

---

## 9.2 Container Sandboxing with `RuntimeClass` (gVisor / Kata)

Standard containers share the host Linux kernel. Sandboxed runtimes isolate
untrusted workloads with a user-space kernel (**gVisor** `runsc`) or lightweight
microVM (**Kata Containers** `kata`):

```yaml
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: gvisor
handler: runsc        # must match runtime handler configured in /etc/containerd/config.toml!
```

Opt a Pod into the sandbox via `spec.runtimeClassName: gvisor`. Verify inside
the running container with `kubectl exec <pod> -- dmesg` or `uname -a`.

See [`manifests/01-psa-and-sandboxing.yaml`](manifests/01-psa-and-sandboxing.yaml).

---

## 9.3 Supply Chain Security (20% of CKS!)

### 9.3.1 Minimal Images & Immutable Digests
- Prefer `distroless`, `scratch`, or pinned `alpine`/`slim` images.
- Strip shells (`sh`/`bash`), compilers, `curl`, `wget`, and package managers in multi-stage builds.
- Pin production images by **immutable SHA-256 digest** (`image: nginx@sha256:...`), never `:latest`.
- Resolve an image digest: `crictl inspecti <image>` or `docker inspect --format='{{index .RepoDigests 0}}' <image>`.

### 9.3.2 Generating SBOMs with Kubernetes `bom` & Trivy
Allowed docs on CKS: `https://kubernetes-sigs.github.io/bom/cli-reference/`

```bash
# Generate an SPDX Software Bill of Materials (SBOM) for an image with `bom`
bom generate --image registry.k8s.io/kube-apiserver:v1.37.0 --output /tmp/sbom.spdx

# Generate SPDX JSON SBOM with `bom` or `trivy`
bom generate --image nginx:1.27-alpine --format json --output /tmp/sbom.spdx.json
trivy image --format spdx-json --output /tmp/trivy-sbom.spdx.json nginx:1.27-alpine

# Inspect an SBOM document outline
bom document outline /tmp/sbom.spdx
```

### 9.3.3 Vulnerability & Static Analysis (`trivy`, `kubesec`, `kube-linter`)
```bash
# Scan container image for HIGH/CRITICAL CVEs (common CKS task: find which Deployment uses a vulnerable image!)
trivy image --severity HIGH,CRITICAL --ignore-unfixed nginx:1.27-alpine

# Scan Kubernetes YAML manifests & Dockerfiles for misconfigurations
trivy config cka-ckad-cks-study/09-workload-isolation-and-supply-chain/manifests/

# Static security risk score of a Pod/Deployment YAML with Kubesec
kubesec scan cka-ckad-cks-study/09-workload-isolation-and-supply-chain/manifests/01-psa-and-sandboxing.yaml

# Lint Kubernetes YAML security best practices with KubeLinter
kube-linter lint cka-ckad-cks-study/09-workload-isolation-and-supply-chain/manifests/
```

### 9.3.4 Artifact Signing & Verification (`cosign`)
```bash
# Verify an OCI image signature against a public key or keyless OIDC identity
cosign verify --key cosign.pub registry.example.com/team/app@sha256:<digest>
```

### 9.3.5 `ImagePolicyWebhook` (Guaranteed CKS Setup Pattern!)
Restricts cluster image admissions by calling an external image-verification
webhook before any Pod is scheduled:

1. Create `/etc/kubernetes/admission/admission-config.yaml` and `/etc/kubernetes/admission/webhook-kubeconfig.yaml` (see [`manifests/02-image-policy-webhook-config.yaml`](manifests/02-image-policy-webhook-config.yaml)).
   - **CRITICAL exam check:** Set **`defaultAllow: false`** so if the webhook backend is unreachable or errors, pods are **REJECTED (fail-closed)**, never silently allowed!
2. Edit `/etc/kubernetes/manifests/kube-apiserver.yaml`:
   - Append `ImagePolicyWebhook` to `--enable-admission-plugins=NodeRestriction,ImagePolicyWebhook`
   - Add `--admission-control-config-file=/etc/kubernetes/admission/admission-config.yaml`
   - Mount `/etc/kubernetes/admission` (`readOnly: true`) via `volumeMounts` + `volumes` (`hostPath`).
3. Verify `kube-apiserver` restarts cleanly (`sudo crictl ps | grep kube-apiserver`) and test creating a Pod with a disallowed image (must be rejected!).

---

## Step 09 Practice Drill

```bash
kubectl apply -f cka-ckad-cks-study/09-workload-isolation-and-supply-chain/manifests/01-psa-and-sandboxing.yaml
kubectl apply -f cka-ckad-cks-study/09-workload-isolation-and-supply-chain/manifests/02-image-policy-webhook-config.yaml

# Confirm hardened Pod is running in `restricted` namespace
kubectl get pod,sa,netpol,cm -n exam-cks

# Confirm PSA rejects a privileged pod immediately
kubectl run bad-pod -n exam-cks --image=nginx:1.27-alpine \
  --overrides='{"spec":{"containers":[{"name":"bad","image":"nginx:1.27-alpine","securityContext":{"privileged":true}}]}}'
# Expected: Error from server (Forbidden): violates PodSecurity "restricted:latest"

# Cleanup
kubectl delete namespace exam-cks --ignore-not-found
kubectl delete runtimeclass gvisor --ignore-not-found
```

---

**Next step:** [Step 10 — Observability, Kubernetes Audit Logs, Falco & Runtime Forensics](../10-observability-audit-and-runtime-sec/README.md)
