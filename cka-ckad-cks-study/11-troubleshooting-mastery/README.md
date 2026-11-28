# Step 11 — Systematic Troubleshooting Mastery

**Applies to:** `CKA` (**Troubleshooting — 30%, highest weight!**) · `CKAD` (Observability & Debugging — 15%) · `CKS` (Control-Plane & Security Recovery)

When something breaks under exam time pressure, guessing wastes 15 minutes.
Follow these deterministic decision trees in exact order.

---

## 11.1 Master Triage Decision Tree

```text
Is `kubectl get nodes` responding?
 ├── NO  -> Section 11.2 (Control Plane / kube-apiserver / etcd / kubeconfig)
 └── YES -> Is a Node `NotReady`?
             ├── YES -> Section 11.3 (Worker Node / kubelet / containerd / CNI)
             └── NO  -> Is a Pod failing (`Pending`, `CrashLoopBackOff`, `ImagePullBackOff`, `CreateContainerConfigError`, `OOMKilled`)?
                         ├── YES -> Section 11.4 (Pod & Workload Debugging)
                         └── NO  -> Is traffic failing (Service, DNS, Ingress, Gateway API, NetworkPolicy)?
                                     ├── YES -> Section 11.5 (Networking Debugging)
                                     └── NO  -> Section 11.6 (Security, RBAC, PSA, AppArmor, Audit & Encryption Failures)
```

---

## 11.2 Control Plane Down (`kubectl` refuses connection or times out)

1. **Check `~/.kube/config` first:** Is `server:` pointing to the right IP and port (`6443`, not a typo like `6444`)?
2. **SSH to the control-plane node and use `crictl` (works without apiserver!):**
   ```bash
   sudo crictl ps -a                                  # find exited/restarting kube-apiserver or etcd
   sudo crictl logs <container-id>                   # exact startup error!
   sudo systemctl status kubelet containerd --no-pager
   sudo journalctl -u kubelet -n 50 --no-pager
   ```
3. **Inspect static pod manifests in `/etc/kubernetes/manifests/`:**
   - Wrong flag spelling (e.g. `--authorizaton-mode` typo)
   - Wrong certificate path or expired cert (`sudo kubeadm certs check-expiration`)
   - Wrong `etcd` client URL (`--etcd-servers=https://127.0.0.1:2379` — typo in port `2379`!)
   - Missing `volumeMounts` / `volumes` after adding `--audit-policy-file`, `--encryption-provider-config`, or `--admission-control-config-file`
   - Wrong `staticPodPath` in `/var/lib/kubelet/config.yaml` (must be `/etc/kubernetes/manifests`)
4. **If `kube-scheduler` or `kube-controller-manager` is broken:**
   - Symptom: new Pods stay `Pending` forever (`kube-scheduler` down) OR Deployments create 0 Pods / ReplicaSets never scale (`kube-controller-manager` down).
   - Check `/etc/kubernetes/manifests/kube-scheduler.yaml` & `kube-controller-manager.yaml` + `sudo crictl logs`.

---

## 11.3 Worker Node `NotReady`

```bash
# 1. From admin workstation: inspect node Conditions & Events
kubectl describe node <node> | tail -n 35
# Look for DiskPressure, MemoryPressure, PIDPressure, NetworkUnavailable, KubeletNotReady

# 2. SSH to the worker node: check systemd services
sudo systemctl status containerd --no-pager
sudo systemctl status kubelet --no-pager
sudo journalctl -u kubelet -n 80 --no-pager
```

Most common exam root causes on a `NotReady` node:
1. **`kubelet` stopped or disabled:** `sudo systemctl enable --now kubelet`
2. **`containerd` stopped or wrong cgroup driver:** check `/etc/containerd/config.toml` (`SystemdCgroup = true`) and restart `containerd` + `kubelet`.
3. **Broken `/etc/kubernetes/kubelet.conf` or `/var/lib/kubelet/config.yaml`:** wrong CA cert path, wrong apiserver port, or YAML syntax error.
4. **Expired node client certificate or swap re-enabled:** check `swapon --show`, `free -h`, `df -h`.
5. **CNI daemon pod crashing:** `kubectl -n kube-system get pods -o wide` (check `cilium`/`calico`/`flannel` pods on that node).

---

## 11.4 Pod & Workload Failures (Exact Symptom → Root Cause)

| Pod Status | First Command | Top Root Causes & Fixes |
|---|---|---|
| **`Pending`** | `kubectl describe pod <p>` (read `Events`) | 1) Insufficient node CPU/RAM requests; 2) Unmatched `nodeSelector`/`nodeAffinity`; 3) Un-tolerated node taint; 4) Unbound PVC (`kubectl describe pvc`); 5) `kube-scheduler` down |
| **`ImagePullBackOff` / `ErrImagePull`** | `kubectl describe pod <p>` | 1) Typo in image name/tag; 2) Private registry missing `imagePullSecrets`; 3) Untrusted registry CA on node `containerd` |
| **`CreateContainerConfigError`** | `kubectl describe pod <p>` | Referenced `ConfigMap` or `Secret` (or specific key inside it) does not exist in the Pod's namespace |
| **`CreateContainerError`** | `kubectl describe pod <p>` | AppArmor/Seccomp profile missing on worker node, non-root check failed (`runAsNonRoot: true` with root image and no `runAsUser`), or read-only rootfs blocking startup write |
| **`CrashLoopBackOff`** | `kubectl logs <p> --previous` | Bad `command`/`args`, app crash on startup, failing `livenessProbe` killing the container, missing env var/config |
| **`OOMKilled` (Exit Code `137`)** | `kubectl describe pod <p>` | Container exceeded `resources.limits.memory` — raise memory limit (and check `LimitRange` / `ResourceQuota`) |
| **Running `0/1` Ready** | `kubectl describe pod <p>` | `readinessProbe` failing (wrong path/port/timeout) — Pod stays running but is excluded from Service `Endpoints`! |

---

## 11.5 Networking & Service Failures

Run these 5 checks in exact order:

```bash
# 1. Does the Service have Endpoints?
kubectl get endpoints,endpointslices -l kubernetes.io/service-name=<svc> -n <ns>
# Empty -> compare `kubectl get svc <svc> -o jsonpath='{.spec.selector}'` vs `kubectl get pods --show-labels`
#          AND check Pod `READY` column (readinessProbe)!

# 2. Do Service `port` -> `targetPort` -> container `containerPort` match?
kubectl describe svc <svc> -n <ns>

# 3. Does DNS resolve inside a Pod?
kubectl run netdbg --rm -it --restart=Never --image=busybox:1.36.1 -n <ns> -- \
  sh -c 'nslookup <svc>.<ns>.svc.cluster.local; wget -qO- --timeout=5 http://<svc>:<port>'

# 4. Is a NetworkPolicy blocking Ingress or Egress (or CoreDNS port 53)?
kubectl get netpol -n <ns> -o yaml

# 5. For Ingress / Gateway API:
kubectl describe ingress <name> -n <ns>     # check ingressClassName, host, pathType, backend svc/port, TLS secret
kubectl describe gateway,httproute -n <ns>  # check Conditions: Accepted=True, Programmed=True, ResolvedRefs=True!
```

---

## 11.6 Security, RBAC, PSA & Admission Failures

- **`Forbidden` (`403`):** Test exact subject with `kubectl auth can-i <verb> <resource> -n <ns> --as=...`; check Role `apiGroups` (e.g. `deployments` is in `"apps"`, NOT `""`!).
- **Pod rejected by Pod Security Admission:** Read the exact violation message — usually missing `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, or `seccompProfile.type: RuntimeDefault`.
- **Pod rejected by `ImagePolicyWebhook`:** Check `defaultAllow: false`, webhook kubeconfig certs, and whether the backend webhook pod/service is up.
- **`kube-apiserver` fails after editing Audit or Encryption config:** Check `sudo crictl logs <apiserver-cid>` — 99% of failures are a missing `hostPath` `volumeMounts`/`volumes` entry or a YAML indentation error in `policy.yaml` / `enc.yaml`.

---

**Next step:** [Step 12 — Full 20-Task Timed Mock Exam & Complete Solutions](../12-full-mock-exams/README.md)
