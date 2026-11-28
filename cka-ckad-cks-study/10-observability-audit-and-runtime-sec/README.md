# Step 10 — Observability, Kubernetes Audit Logs, Falco & Runtime Forensics

**Applies to:** `CKS` (Monitoring, Logging & Runtime Security — **20%**) · `CKAD` (Observability — 15%) · `CKA` (Monitoring & Streams — 30% domain)

Master built-in Kubernetes observability, API server audit logging, Falco
behavioral threat detection, runtime container immutability, and live attack
forensics.

---

## 10.1 Built-in CLI Observability & Ephemeral Debugging

```bash
# Resource consumption (requires metrics-server)
kubectl top nodes --sort-by=memory
kubectl top pods -A --sort-by=cpu
kubectl top pods -n exam-workloads --containers

# Container output streams
kubectl logs <pod> -c <container> --tail=100
kubectl logs <pod> --previous                       # crashed container logs!
kubectl logs -l app=demo-api --all-containers=true --since=10m

# Cluster events sorted chronologically
kubectl get events -A --sort-by='.lastTimestamp'

# Ephemeral debug container (for distroless / minimal images without a shell!)
kubectl debug -it <pod> --image=busybox:1.36.1 --target=<container>
# Debug a node directly via privileged chroot container:
kubectl debug node/<node-name> -it --image=ubuntu:24.04
```

---

## 10.2 Kubernetes API Server Audit Logging (Guaranteed CKS Skill!)

Audit logs record **who** did **what**, **when**, on **which resource**, and **what happened**.

### 4 Audit Levels (first matching rule wins!)
1. **`None`** — do not log (use for noisy `/healthz`, `/readyz`, `/version`)
2. **`Metadata`** — log request metadata (user, timestamp, resource, verb) — **ALWAYS use for `secrets` so Secret data is NEVER written to log files!**
3. **`Request`** — metadata + request body (no response body)
4. **`RequestResponse`** — metadata + request body + response body (use selectively on high-risk RBAC/Pod mutations)

### Exact 3-step `kube-apiserver` setup
1. Create `/etc/kubernetes/audit/policy.yaml` (see [`manifests/01-audit-policy.yaml`](manifests/01-audit-policy.yaml)).
2. Create log directory on control plane: `sudo mkdir -p /var/log/kubernetes/audit`.
3. Add flags AND matching `volumeMounts` + `volumes` (`hostPath`) to `/etc/kubernetes/manifests/kube-apiserver.yaml`:
   ```text
   --audit-policy-file=/etc/kubernetes/audit/policy.yaml
   --audit-log-path=/var/log/kubernetes/audit/audit.log
   --audit-log-maxage=30
   --audit-log-maxbackup=10
   --audit-log-maxsize=100
   ```
   > **Exam trap:** Remember to mount BOTH `/etc/kubernetes/audit` (`readOnly: true`) AND `/var/log/kubernetes/audit` (writable!) in `kube-apiserver.yaml`, or `kube-apiserver` will fail to start or lose logs on restart!

### Investigating audit logs with `jq`
```bash
# Find who deleted or modified a Secret or Pod
sudo jq -c 'select(.objectRef.resource=="secrets" and .verb!="get") | {time:.requestReceivedTimestamp, user:.user.username, verb:.verb, ns:.objectRef.namespace, name:.objectRef.name, code:.responseStatus.code}' /var/log/kubernetes/audit/audit.log

# Find forbidden (403) or unauthorized (401) attempts
sudo jq -c 'select(.responseStatus.code==403 or .responseStatus.code==401) | {user:.user.username, verb:.verb, uri:.requestURI, code:.responseStatus.code}' /var/log/kubernetes/audit/audit.log
```

---

## 10.3 Behavioral Threat Detection with Falco (Guaranteed CKS Skill!)

Allowed docs on CKS: `https://falco.org/docs/`

- Default rules: `/etc/falco/falco_rules.yaml` (do **NOT** edit directly — read for reference!).
- Custom overrides & new rules: `/etc/falco/falco_rules.local.yaml` (override rule `output:` or `priority:` here, then `sudo systemctl restart falco`).
- See [`manifests/02-falco-custom-rules.yaml`](manifests/02-falco-custom-rules.yaml) for custom exam-ready rules.

### Must-know Falco output fields (memorize!)
`%evt.time`, `%user.name`, `%user.uid`, `%proc.name`, `%proc.cmdline`, `%fd.name`, `%container.id`, `%container.name`, `%container.image.repository`, `%k8s.pod.name`, `%k8s.ns.name`

### Running & filtering Falco on a worker node
```bash
# Run Falco in foreground for 30 seconds to catch an active rogue container
sudo falco -M 30 -r /etc/falco/falco_rules.yaml -r /etc/falco/falco_rules.local.yaml

# Stream systemd Falco alerts
sudo journalctl -u falco -f
```

---

## 10.4 Container Runtime Immutability & Live Attack Forensics

### Enforcing immutability
- Set `readOnlyRootFilesystem: true` + mount `emptyDir` ONLY for writable scratch paths (`/tmp`, `/var/cache/nginx`).
- Never mount `/var/run/docker.sock` or `/run/containerd/containerd.sock` into application Pods.
- Remove interactive shells/debug utilities in production images.

### Live Incident Forensics Runbook (trace a suspicious host process → Pod!)
```bash
# 1. Identify suspicious process on the worker node (e.g. crypto miner or reverse shell)
ps aux --sort=-%cpu | head -n 20
sudo ss -tulpn

# 2. Map host PID -> container ID -> Pod name & Namespace
cat /proc/<PID>/cgroup                              # grab container ID
sudo crictl ps                                      # find container ID + POD ID
sudo crictl inspect <CONTAINER_ID> | jq '.info.config.labels'
# Look at labels: io.kubernetes.pod.name, io.kubernetes.pod.namespace, io.kubernetes.container.name

# 3. Inspect open files & network sockets of the compromised process BEFORE terminating
sudo ls -l /proc/<PID>/exe
sudo lsof -p <PID>

# 4. Quarantine / delete the compromised workload safely
kubectl delete pod <pod-name> -n <ns> --force --grace-period=0
# (If owned by a Deployment/DaemonSet, scale to 0 or delete the parent controller!)
```

---

## Step 10 Practice Drill

```bash
kubectl create namespace exam-cks --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f cka-ckad-cks-study/10-observability-audit-and-runtime-sec/manifests/01-audit-policy.yaml
kubectl apply -f cka-ckad-cks-study/10-observability-audit-and-runtime-sec/manifests/02-falco-custom-rules.yaml
kubectl get cm -n exam-cks

# Cleanup
kubectl delete namespace exam-cks --ignore-not-found
```

---

**Next step:** [Step 11 — Systematic Troubleshooting Mastery](../11-troubleshooting-mastery/README.md)
