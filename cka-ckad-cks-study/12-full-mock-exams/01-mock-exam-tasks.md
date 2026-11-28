# Full Unified Mock Exam — 20 Hands-On Tasks (100 Points / 120 Minutes)

Solve every task in order (or flag slow tasks and return). Do **not** look at
[`02-mock-exam-solutions.md`](02-mock-exam-solutions.md) until your timer ends.

> **Note:** Tasks marked `[Cluster Admin / Node]` require SSH access to a
> `kubeadm` control-plane or worker VM (practice on a disposable `kubeadm` VM or
> Kind/Vagrant lab). All other tasks run on any standard Kubernetes cluster.

---

### Task 1 — Imperative JSONPath & Node Inspection *(3 pts · CKA/CKAD)*
Write a single `kubectl` command that outputs every node's `NAME`, `INTERNAL-IP`,
and `KUBELET-VERSION` (tab-separated, one node per line) to `/tmp/nodes-report.txt`.

### Task 2 — `etcd` Snapshot Backup & Restore Plan *(7 pts · CKA)* `[Cluster Admin / Node]`
On the control-plane node, inspect `/etc/kubernetes/manifests/etcd.yaml` to get
the exact TLS certificate paths and client endpoint, take an `etcd` v3 snapshot
to `/tmp/exam-etcd.db`, verify its status table, and write the exact restore
directory and static pod field change needed to restore into
`/var/lib/etcd-exam-restore`.

### Task 3 — `kubeadm` Minor-Version Upgrade Sequence *(6 pts · CKA/CKS)* `[Cluster Admin / Node]`
Outline and execute (on a disposable test cluster) the exact control-plane +
worker upgrade order from `v1.36.x` to `v1.37.x`: draining, unholding packages,
`kubeadm upgrade plan/apply` vs `kubeadm upgrade node`, restarting `kubelet`,
and uncordoning.

### Task 4 — Multi-Container Pod with `initContainer` & Native Sidecar *(6 pts · CKAD)*
In namespace `mock-dev`:
1. Create a Deployment `log-app` (`replicas: 2`) with a shared `emptyDir` volume.
2. Add an `initContainer` `seed` (`busybox:1.36.1`) that writes `ready` to `/work/app.log`.
3. Add a **native sidecar** (`initContainers[].restartPolicy: Always`) named `shipper` (`busybox:1.36.1`) running `tail -n+1 -F /var/log/app/app.log` (read-only mount).
4. Main container `web` (`nginx:1.27-alpine`) exposes port `80` with a `readinessProbe` (`httpGet / :80`, `periodSeconds: 5`) and `livenessProbe` (`httpGet / :80`, `initialDelaySeconds: 10`).

### Task 5 — Native Canary Deployment (25% Traffic) *(5 pts · CKAD)*
In namespace `mock-dev`, expose `app=shop` via Service `shop-svc` (port 80) with
Deployment `shop-v1` (3 replicas, `app=shop,version=v1`) and Deployment `shop-v2`
(1 replica, `app=shop,version=v2`) so ~25% of traffic reaches `v2`. Verify 4
endpoints appear under `shop-svc`.

### Task 6 — Parallel `Job` & Hardened `CronJob` *(4 pts · CKAD/CKA)*
In namespace `mock-dev`:
1. Create a `Job` `batch-run` (`busybox:1.36.1`) requiring `completions: 4`, `parallelism: 2`, `backoffLimit: 1`, `activeDeadlineSeconds: 45`.
2. Create a `CronJob` `ping-cron` scheduled every 5 minutes (`concurrencyPolicy: Forbid`, `successfulJobsHistoryLimit: 2`) running `date -u`, then trigger one immediate manual Job from it.

### Task 7 — Dedicated Node via Taint + Toleration + Required `nodeAffinity` *(5 pts · CKA)*
Label a worker node `tier=payments` and taint it `tier=payments:NoSchedule`.
Deploy `payments-api` (`nginx:1.27-alpine`, 1 replica) in namespace `mock-sched`
so it **tolerates** the taint AND **requires** `nodeAffinity` `tier In [payments]`.
Remove the taint & label after verifying placement.

### Task 8 — `ResourceQuota`, `LimitRange`, `HPA` v2 & `PDB` *(5 pts · CKA/CKAD)*
In namespace `mock-sched`:
1. Create a `LimitRange` setting container default requests `50m` CPU / `64Mi` RAM and default limits `200m` CPU / `128Mi` RAM.
2. Create a `ResourceQuota` capping `requests.cpu: "2"`, `limits.memory: 2Gi`, `pods: "10"`.
3. Create an `autoscaling/v2` `HPA` scaling `payments-api` from `2` to `6` replicas at `70%` CPU utilization, and a `PodDisruptionBudget` enforcing `minAvailable: 1`.

### Task 9 — Projected ConfigMap/Secret Volume & Dynamic PVC *(5 pts · CKA/CKAD)*
In namespace `mock-store`:
1. Create ConfigMap `cfg` (`MODE=prod`, `app.ini=[main]\nok=1`) and Secret `cred` (`token=s3cr3t`).
2. Create a `100Mi` `ReadWriteOnce` PVC `data-pvc`.
3. Create a non-root Pod `store-pod` (`runAsUser: 10001`, `readOnlyRootFilesystem: true`) that consumes `MODE` as an env var, mounts `app.ini` + `token` via a read-only `projected` volume (`defaultMode: 0400`) at `/etc/app`, and mounts `data-pvc` at `/data`.

### Task 10 — Kubernetes Gateway API (`Gateway` + `HTTPRoute` Redirect & Split) *(6 pts · CKA)*
In namespace `mock-net`, create:
1. A `Gateway` `mock-gw` (`gatewayClassName: cilium`) with HTTP (`80`) and HTTPS (`443`, `Terminate`, Secret `mock-tls`) listeners for `app.mock.local`.
2. An `HTTPRoute` redirecting all HTTP traffic on `app.mock.local` to HTTPS (`301`).
3. An `HTTPRoute` on the HTTPS listener splitting `/` traffic `80/20` between Services `svc-v1:80` and `svc-v2:80`.

### Task 11 — Zero-Trust `NetworkPolicy` (Default-Deny + AND Rule + Metadata Block) *(6 pts · CKA/CKAD/CKS)*
In namespace `mock-net`:
1. Apply a default-deny Ingress + Egress `NetworkPolicy`.
2. Allow Ingress on TCP `80` to pods labeled `app=db` **ONLY** from pods labeled `role=api` inside namespaces labeled `env=prod` (**AND** rule, not OR!).
3. Allow Egress to CoreDNS (`kube-system` / `k8s-app=kube-dns` TCP/UDP `53`) AND outbound TCP `443` to `0.0.0.0/0` **EXCEPT** `169.254.169.254/32`.

### Task 12 — Pod-to-Pod Encryption (Istio `STRICT` mTLS) *(4 pts · CKS)*
Enable Istio sidecar injection on namespace `mock-net` and create a
`security.istio.io/v1` `PeerAuthentication` policy enforcing `STRICT` mTLS for
all workloads in `mock-net`.

### Task 13 — Helm v3 & Kustomize Overlay *(5 pts · CKA/CKAD)*
1. Using Kustomize (`07-packaging-and-extensibility/manifests`), render the bundle and verify `namePrefix: stage-`, `replicas: 2`, image tag `1.27.4-alpine`, and the hashed ConfigMap name.
2. Write the exact Helm commands to inspect default values of a chart, upgrade/install into namespace `mock-helm` with `--set replicaCount=2`, inspect release history, and roll back to revision 1.

### Task 14 — X.509 CSR User Auth + Least-Privilege RBAC + SA Hardening *(6 pts · CKA/CKAD/CKS)*
In namespace `mock-sec`:
1. Disable token auto-mounting on the `default` ServiceAccount.
2. Create ServiceAccount `ci-reader` (`automountServiceAccountToken: false`), a `Role` granting ONLY `get,list` on `pods` and `get` on ConfigMap `public-cfg` (via `resourceNames`), and bind them.
3. Verify with `kubectl auth can-i` that `ci-reader` CAN `list pods` and CANNOT `get secrets`.
4. Generate an OpenSSL CSR for user `dev1` (group `qa`), submit a `certificates.k8s.io/v1` `CertificateSigningRequest` (`signerName: kubernetes.io/kube-apiserver-client`), and approve it.

### Task 15 — Pod Security Admission (`restricted`) & `RuntimeClass` Sandboxing *(5 pts · CKS)*
Label namespace `mock-sec` with `pod-security.kubernetes.io/enforce=restricted`
and `warn=restricted`. Create a `RuntimeClass` `gvisor` (`handler: runsc`).
Deploy a Pod `sec-pod` in `mock-sec` that passes `restricted` PSA (`runAsNonRoot: true`,
`runAsUser: 10001`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`,
`capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`, writable `/tmp` `emptyDir`).

### Task 16 — CIS Benchmark, AppArmor & Seccomp Hardening *(5 pts · CKS)* `[Cluster Admin / Node]`
1. List the exact flags to remediate in `/etc/kubernetes/manifests/kube-apiserver.yaml` and `/var/lib/kubelet/config.yaml` when `kube-bench` reports anonymous auth enabled, `AlwaysAllow` authorization, profiling enabled, and `readOnlyPort: 10255`.
2. Load AppArmor profile `/etc/apparmor.d/deny-write` on a worker node and configure a Pod container with native `securityContext.appArmorProfile` (`type: Localhost`) and `seccompProfile` (`type: Localhost`, `localhostProfile: profiles/audit.json`).

### Task 17 — Encrypting Secrets at Rest in `etcd` *(5 pts · CKS)* `[Cluster Admin / Node]`
Create `/etc/kubernetes/enc/enc.yaml` (`EncryptionConfiguration` using `aescbc`
with a 32-byte random base64 key followed by `identity: {}`), configure
`kube-apiserver` to load it, force re-encryption of all existing Secrets, and
verify the `k8s:enc:aescbc:v1:` prefix in `etcd`.

### Task 18 — Supply Chain: `bom` SBOM, Trivy Scan & `ImagePolicyWebhook` *(5 pts · CKS)*
1. Generate an SPDX SBOM for `nginx:1.27-alpine` using `bom` and scan it for `HIGH,CRITICAL` CVEs with `trivy`.
2. Configure `ImagePolicyWebhook` (`AdmissionConfiguration` + `image-policy-config.json` with `defaultAllow: false` + `kube-apiserver` flags & volume mounts).

### Task 19 — Audit Policy & Falco Runtime Rule *(4 pts · CKS)*
1. Write an `audit.k8s.io/v1` `Policy` that drops `/healthz*`, logs `secrets` at `Metadata`, and logs `Pod`/`Role` mutations in `mock-sec` at `RequestResponse`.
2. Write a Falco rule in `/etc/falco/falco_rules.local.yaml` alerting whenever a container opens `/etc/shadow`, outputting `%evt.time,%user.name,%proc.name,%container.id,%k8s.pod.name,%k8s.ns.name`.

### Task 20 — End-to-End Troubleshooting Scenario *(3 pts · CKA/CKAD/CKS)*
A Service `broken-svc` in `mock-dev` returns connection refused even though 2
Pods are `Running`. Write the exact 4 diagnostic commands to pinpoint whether
the cause is (a) empty Endpoints / selector mismatch, (b) failing `readinessProbe`,
(c) wrong `targetPort`, or (d) a blocking `NetworkPolicy`, and fix it.

---

**Check your answers:** [`02-mock-exam-solutions.md`](02-mock-exam-solutions.md)
