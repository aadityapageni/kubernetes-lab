# Step 08 — AuthN/AuthZ, RBAC, ServiceAccounts, CIS Hardening, AppArmor & Seccomp

**Applies to:** `CKA` (RBAC 25% domain) · `CKAD` (AuthN/AuthZ/SA 25% domain) · `CKS` (Cluster Setup 15%, Cluster Hardening 15%, System Hardening 10%)

Master identity and access control (X.509 CSRs, least-privilege RBAC,
ServiceAccount hardening), CIS benchmark remediation (`kube-bench`), and Linux
host/kernel confinement (**AppArmor** & **Seccomp**).

---

## 8.1 User Authentication via Kubernetes `CertificateSigningRequest` (CSR)

Kubernetes does not store "User" objects. Normal users authenticate with X.509
client certificates signed by the cluster CA (`CN` = username, `O` = group):

```bash
# 1. Generate private key & CSR (CN=alice, O=developers)
openssl genrsa -out alice.key 2048
openssl req -new -key alice.key -out alice.csr -subj "/CN=alice/O=developers"
CSR_B64=$(base64 -w0 alice.csr)

# 2. Submit CertificateSigningRequest (`certificates.k8s.io/v1`)
#    See manifests/csr-example.yaml — replace REPLACE_WITH_BASE64_CSR with $CSR_B64
#    signerName MUST be: kubernetes.io/kube-apiserver-client
kubectl apply -f csr-alice.yaml

# 3. Approve CSR and extract the signed certificate
kubectl certificate approve alice-csr
kubectl get csr alice-csr -o jsonpath='{.status.certificate}' | base64 -d > alice.crt

# 4. Add credentials & context to kubeconfig and test
kubectl config set-credentials alice --client-certificate=alice.crt --client-key=alice.key --embed-certs=true
kubectl config set-context alice-ctx --cluster=kubernetes --user=alice --namespace=exam-rbac
kubectl auth can-i list pods -n exam-rbac --as=alice --as-group=developers
```

---

## 8.2 Least-Privilege RBAC & Auditing Dangerous Bindings

| Object | Scope | Grants |
|---|---|---|
| `Role` | Single namespace | Permissions inside that namespace |
| `ClusterRole` | Cluster-wide | Cluster-scoped resources (`nodes`, `pv`, `namespaces`) OR reusable template across namespaces |
| `RoleBinding` | Single namespace | Binds a `Role` **or `ClusterRole`** to subjects inside that one namespace |
| `ClusterRoleBinding` | Cluster-wide | Binds a `ClusterRole` across **all** namespaces |

```bash
# Audit dangerous cluster-admin bindings (CKS favorite!)
kubectl get clusterrolebindings -o json | jq -r '.items[] | select(.roleRef.name=="cluster-admin") | .metadata.name'

# Test exact permissions with `auth can-i`
kubectl auth can-i get secrets -n exam-rbac --as=system:serviceaccount:exam-rbac:app-reader
kubectl auth can-i --list -n exam-rbac --as=system:serviceaccount:exam-rbac:app-reader
```

> **Exam detail:** `resourceNames: ["specific-config"]` restricts `get`/`update`/`patch`/`delete` to named objects only (cannot restrict `list`/`create`!).

---

## 8.3 ServiceAccount Hardening (CKS & CKAD Core Competency!)

1. **Never** run application workloads as the `default` ServiceAccount.
2. Disable auto-mounting on the `default` ServiceAccount in every namespace:
   ```bash
   kubectl patch sa default -n exam-rbac -p '{"automountServiceAccountToken": false}'
   ```
3. Set `automountServiceAccountToken: false` on custom `ServiceAccount`s (and/or Pod spec) unless the workload actually calls the Kubernetes API.
4. Use **bound, time-limited tokens** (`kubectl create token <sa> --duration=10m -n <ns>` or `projected.sources[].serviceAccountToken`) instead of legacy static non-expiring Secret tokens.

See [`manifests/rbac-and-sa-hardening.yaml`](manifests/rbac-and-sa-hardening.yaml).

---

## 8.4 CIS Benchmark & API Server / Kubelet / `etcd` Hardening (`kube-bench`)

```bash
kube-bench run --targets master
kube-bench run --targets node
kube-bench run --targets etcd
```

### Must-know CIS remediations (memorize exact file paths & flags!)

| Component | Config File | Required Hardening Settings |
|---|---|---|
| **`kube-apiserver`** | `/etc/kubernetes/manifests/kube-apiserver.yaml` | `--anonymous-auth=false`, `--authorization-mode=Node,RBAC` (NEVER `AlwaysAllow`!), `--profiling=false`, `--enable-admission-plugins=NodeRestriction,...`, `--audit-policy-file=...`, `--encryption-provider-config=...`, remove `--insecure-port` |
| **`kubelet`** | `/var/lib/kubelet/config.yaml` (then `systemctl restart kubelet`) | `authentication.anonymous.enabled: false`, `authentication.webhook.enabled: true`, `authentication.x509.clientCAFile: /etc/kubernetes/pki/ca.crt`, `authorization.mode: Webhook` (NEVER `AlwaysAllow`!), `readOnlyPort: 0`, `protectKernelDefaults: true` |
| **`etcd`** | `/etc/kubernetes/manifests/etcd.yaml` | `--client-cert-auth=true`, `--peer-client-cert-auth=true`, `--auto-tls=false`, `--peer-auto-tls=false`, `chown etcd:etcd /var/lib/etcd`, `chmod 700 /var/lib/etcd` |
| **Controller Mgr / Scheduler** | `/etc/kubernetes/manifests/kube-controller-manager.yaml`, `kube-scheduler.yaml` | `--profiling=false`, `--bind-address=127.0.0.1` |
| **File permissions** | Control-plane host | `chmod 600 /etc/kubernetes/manifests/*.yaml /etc/kubernetes/admin.conf /etc/kubernetes/pki/*.key` |

> **Critical safety check before editing static pods:** Always copy `/etc/kubernetes/manifests/kube-apiserver.yaml` to `/tmp/kube-apiserver.yaml.bak` first! If a typo breaks the API server, copy the backup back or inspect `sudo crictl ps -a && sudo crictl logs <id>`.

---

## 8.5 Linux Host & Kernel Hardening: OS Surface, AppArmor & Seccomp

### 8.5.1 Minimize host OS & network attack surface
```bash
# List listening TCP/UDP ports & owning processes
sudo ss -tulpn

# Stop and disable unnecessary host services (e.g. apache2, telnet, nginx on host)
sudo systemctl disable --now <service>
sudo apt-get purge -y <unneeded-package>

# Check non-root users / sudoers / SSH config
cat /etc/passwd | grep -v nologin | grep -v false
grep -E "PermitRootLogin|PasswordAuthentication" /etc/ssh/sshd_config
```

### 8.5.2 AppArmor (Linux Mandatory Access Control)
1. **Load the profile on EVERY worker node** where the Pod might schedule (otherwise Pod stays stuck in `CreateContainerError`!):
   ```bash
   sudo aa-status                                    # list loaded profiles
   sudo apparmor_parser -q /etc/apparmor.d/deny-write # load profile into kernel
   sudo aa-status | grep deny-write                   # confirm loaded in enforce mode
   ```
2. **Apply in Pod/Container `securityContext`** (native GA field in K8s >= 1.30):
   ```yaml
   securityContext:
     appArmorProfile:
       type: Localhost
       localhostProfile: deny-write   # exact profile name from `aa-status` (NOT the filename!)
   ```

### 8.5.3 Seccomp (System Call Filtering)
- **Built-in default (always passes `restricted` PSA):**
  ```yaml
  securityContext:
    seccompProfile:
      type: RuntimeDefault
  ```
- **Custom Localhost profile:** Place the JSON profile under `/var/lib/kubelet/seccomp/profiles/audit.json` on worker nodes and reference:
  ```yaml
  securityContext:
    seccompProfile:
      type: Localhost
      localhostProfile: profiles/audit.json   # relative to /var/lib/kubelet/seccomp/!
  ```
- Verify seccomp is active inside a running Pod: `kubectl exec <pod> -- grep Seccomp /proc/1/status` (`Seccomp: 2` = filter mode active!).

---

## Step 08 Practice Drill

```bash
kubectl apply -f cka-ckad-cks-study/08-authn-authz-and-cluster-hardening/manifests/rbac-and-sa-hardening.yaml
kubectl auth can-i get pods -n exam-rbac --as=system:serviceaccount:exam-rbac:app-reader      # yes
kubectl auth can-i get secrets -n exam-rbac --as=system:serviceaccount:exam-rbac:app-reader   # no
kubectl auth can-i delete pods -n exam-rbac --as=system:serviceaccount:exam-rbac:app-reader   # no

# Cleanup
kubectl delete namespace exam-rbac --ignore-not-found
```

---

**Next step:** [Step 09 — Workload Isolation, Pod Security Admission, Sandboxing & Supply Chain Security](../09-workload-isolation-and-supply-chain/README.md)
