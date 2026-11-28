# Step 02 — Cluster Architecture, `kubeadm`, Upgrades, PKI & `etcd`

**Applies to:** `CKA` (25%) · `CKS` (Cluster Setup & Hardening — upgrades & binary verification)

This module covers the control plane from the ground up: how every component
boots, how CRI/CNI/CSI plug in, how to bootstrap and upgrade clusters with
`kubeadm`, how to back up and restore `etcd`, how to inspect and renew cluster
certificates, and how to verify platform binaries before deployment.

---

## 2.1 Control-plane & node architecture

| Component | Where it runs | How it runs (kubeadm) | Key config / port |
|---|---|---|---|
| `kube-apiserver` | Control plane | Static Pod (`/etc/kubernetes/manifests/kube-apiserver.yaml`) | TCP `6443` — only component talking directly to `etcd` |
| `etcd` | Control plane (or external) | Static Pod (`/etc/kubernetes/manifests/etcd.yaml`) | TCP `2379` (client), `2380` (peer), data in `/var/lib/etcd` |
| `kube-scheduler` | Control plane | Static Pod (`/etc/kubernetes/manifests/kube-scheduler.yaml`) | Watches unscheduled Pods, assigns `spec.nodeName` |
| `kube-controller-manager` | Control plane | Static Pod (`/etc/kubernetes/manifests/kube-controller-manager.yaml`) | Runs Deployment/RS/Node/Job/SA/Token controllers |
| `kubelet` | **Every node** | systemd service (`systemctl status kubelet`) | `/var/lib/kubelet/config.yaml`, `/etc/kubernetes/kubelet.conf`, TCP `10250` |
| `kube-proxy` | Every node (unless replaced by Cilium eBPF) | DaemonSet in `kube-system` | Programs Service ClusterIP/NodePort rules (`iptables`/`ipvs`/`nftables`) |
| `CoreDNS` | Cluster pods | Deployment in `kube-system` | UDP/TCP `53`, ConfigMap `coredns` |

### Extension interfaces (CKA competency)
- **CRI (Container Runtime Interface):** How `kubelet` talks to `containerd` or `CRI-O` over a Unix socket (`/run/containerd/containerd.sock`). Debug with `crictl` (configure `/etc/crictl.yaml` with `runtime-endpoint: unix:///run/containerd/containerd.sock`).
- **CNI (Container Network Interface):** Assigns Pod IPs and enforces `NetworkPolicy` (Cilium, Calico, Flannel). Configs live in `/etc/cni/net.d/` and binaries in `/opt/cni/bin/`.
- **CSI (Container Storage Interface):** Dynamically provisions, attaches, mounts, snapshots, and expands PersistentVolumes (Longhorn, Ceph/Rook, cloud EBS/PD).

---

## 2.2 Preparing Linux infrastructure for `kubeadm`

```bash
# 1. Disable swap (kubelet requirement unless failSwapOn is configured)
sudo swapoff -a
sudo sed -i '/ swap / s/^\(.*\)$/#\1/g' /etc/fstab

# 2. Load kernel modules & enable IPv4 forwarding + bridged traffic inspection
cat <<'EOF' | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
EOF
sudo modprobe overlay
sudo modprobe br_netfilter

cat <<'EOF' | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sudo sysctl --system

# 3. Ensure containerd uses systemd cgroups (critical — mismatch causes kubelet crash loops!)
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml >/dev/null
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sudo systemctl restart containerd
```

---

## 2.3 Creating & managing clusters with `kubeadm` (including HA)

- **Stacked etcd HA (most common):** 3 (or 5 — always odd for Raft quorum `N/2 + 1`) control-plane nodes running local `etcd` behind a load balancer (`--control-plane-endpoint="lb.example.local:6443" --upload-certs`).
- **External etcd HA:** Dedicated 3-node `etcd` cluster separate from control-plane nodes (`ClusterConfiguration.etcd.external`).

```bash
# Initialize first control-plane node (HA-ready)
sudo kubeadm init \
  --control-plane-endpoint="k8s-api.lab.local:6443" \
  --pod-network-cidr="10.244.0.0/16" \
  --upload-certs

# Generate a fresh worker join command anytime on a control-plane node
kubeadm token create --print-join-command

# Generate a fresh control-plane join command (new certificate key)
sudo kubeadm init phase upload-certs --upload-certs
```

---

## 2.4 Upgrading a `kubeadm` cluster (guaranteed exam task — CKA & CKS!)

> **Golden Rules:**
> 1. Never skip a minor version (e.g. `1.35` → `1.36` → `1.37`, never `1.35` → `1.37`).
> 2. Upgrade **first control-plane node** (`kubeadm upgrade apply`), then **other control-plane nodes** (`kubeadm upgrade node`), then **worker nodes** (`kubeadm upgrade node`).
> 3. Always update the Kubernetes apt repository (`pkgs.k8s.io/core:/stable:/v1.XX/deb/`) before installing the target minor version!

### Step A — Upgrade the first control-plane node

```bash
# 1. From admin workstation: drain the control-plane node
kubectl drain <cp-node> --ignore-daemonsets --delete-emptydir-data

# 2. SSH into <cp-node>: switch apt repo to target minor version (e.g. v1.37), then upgrade kubeadm
sudo apt-mark unhold kubeadm
sudo apt-get update && sudo apt-get install -y kubeadm='1.37.*'
sudo apt-mark hold kubeadm
kubeadm version

# 3. Preview and apply the control-plane upgrade
sudo kubeadm upgrade plan
sudo kubeadm upgrade apply v1.37.x   # use exact version shown by `upgrade plan`

# 4. Upgrade kubelet & kubectl and restart kubelet
sudo apt-mark unhold kubelet kubectl
sudo apt-get update && sudo apt-get install -y kubelet='1.37.*' kubectl='1.37.*'
sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload
sudo systemctl restart kubelet

# 5. Back on admin workstation: uncordon and verify version
kubectl uncordon <cp-node>
kubectl get nodes
```

### Step B — Upgrade each worker node (and secondary control-plane nodes)

```bash
# 1. Drain from admin workstation
kubectl drain <worker-node> --ignore-daemonsets --delete-emptydir-data

# 2. SSH into <worker-node>: upgrade kubeadm, run `kubeadm upgrade node`, upgrade kubelet & kubectl
sudo apt-mark unhold kubeadm
sudo apt-get update && sudo apt-get install -y kubeadm='1.37.*'
sudo apt-mark hold kubeadm
sudo kubeadm upgrade node

sudo apt-mark unhold kubelet kubectl
sudo apt-get update && sudo apt-get install -y kubelet='1.37.*' kubectl='1.37.*'
sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload
sudo systemctl restart kubelet

# 3. Uncordon from admin workstation
kubectl uncordon <worker-node>
kubectl get nodes -o wide
```

---

## 2.5 PKI & certificate lifecycle (`kubeadm certs`)

All cluster certificates live under `/etc/kubernetes/pki/`.

```bash
# Check expiration of every control-plane certificate
sudo kubeadm certs check-expiration

# Renew all control-plane certificates (or a single one, e.g. apiserver)
sudo kubeadm certs renew all

# Inspect a specific cert with openssl (SANs, Issuer, Dates)
sudo openssl x509 -in /etc/kubernetes/pki/apiserver.crt -text -noout | grep -E "Subject:|Issuer:|Not After|DNS:|IP Address:"
```

---

## 2.6 `etcd` backup & restore (guaranteed CKA exam task!)

Helper script: [`scripts/etcd-backup-restore.sh`](scripts/etcd-backup-restore.sh).

### Step 1 — Always read exact cert & endpoint flags from `/etc/kubernetes/manifests/etcd.yaml`

```bash
sudo grep -E "listen-client-urls|trusted-ca-file|cert-file|key-file|data-dir" /etc/kubernetes/manifests/etcd.yaml
```

### Step 2 — Take a snapshot and verify it

```bash
ETCDCTL_API=3 sudo etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /opt/etcd-backup.db

# Verify snapshot integrity (etcdutl is preferred on etcd v3.5+; falls back to etcdctl)
ETCDCTL_API=3 sudo etcdutl snapshot status /opt/etcd-backup.db --write-out=table
```

### Step 3 — Restore a snapshot safely (ZERO mistakes!)

> **Critical exam trap:** NEVER overwrite `/var/lib/etcd` in place while `etcd` is running!
> Always restore to a **NEW** host directory (e.g. `/var/lib/etcd-restored`),
> then update ONLY `spec.volumes[name=etcd-data].hostPath.path` in
> `/etc/kubernetes/manifests/etcd.yaml`! Leave the container's `--data-dir` and
> `volumeMounts[].mountPath` pointing at `/var/lib/etcd`!

```bash
# 1. Restore to a brand-new host directory
ETCDCTL_API=3 sudo etcdutl snapshot restore /opt/etcd-backup.db \
  --data-dir=/var/lib/etcd-restored

# 2. Edit /etc/kubernetes/manifests/etcd.yaml:
#    Change ONLY:
#      volumes:
#        - hostPath:
#            path: /var/lib/etcd-restored   # <-- changed from /var/lib/etcd
#            type: DirectoryOrCreate
#          name: etcd-data

# 3. Wait ~20–40s for kubelet to recreate the etcd pod (and apiserver to reconnect), then verify:
sudo crictl ps | grep -E "etcd|kube-apiserver"
kubectl get pods -A
```

---

## 2.7 Verifying platform binaries before deploying (CKS competency!)

Before installing or upgrading `kubectl`, `kubeadm`, `kubelet`, or `etcd`,
always verify cryptographic checksums against official release hashes:

```bash
# Example: verify SHA-256 checksum of a downloaded binary
curl -LO "https://dl.k8s.io/release/v1.37.0/bin/linux/amd64/kubectl"
curl -LO "https://dl.k8s.io/release/v1.37.0/bin/linux/amd64/kubectl.sha256"
echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check
# Expected: kubectl: OK

# When a question gives a SHA-512 hash:
sha512sum /usr/local/bin/kube-apiserver
# Compare exact hex digest against the published release hash; reject if even 1 char differs!
```

---

## Step 02 Practice Drill

1. Inspect your cluster's node versions, container runtime, and `kube-system` static pods:
   ```bash
   kubectl get nodes -o wide
   kubectl get pods -n kube-system -o wide
   ```
2. Run `./cka-ckad-cks-study/02-cluster-architecture-and-lifecycle/scripts/etcd-backup-restore.sh --help` and trace all 3 steps of backup → status → restore.
3. Practice verifying a binary checksum with `sha256sum` / `sha512sum`.

---

**Next step:** [Step 03 — Workloads, Container Images, Multi-Container Patterns & Probes](../03-workloads-images-and-patterns/README.md)
