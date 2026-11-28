# Step 01 — Cluster Foundation & CKA Readiness

Before deploying workloads, observability, or GitOps controllers, verify the
cluster control plane, networking, storage provisioner, and container runtime
registry trust.

> **Note:** All manifests in this step are prepared for you to review and apply
> when ready. Nothing is applied automatically.

## Architecture

```mermaid
flowchart TB
    kubectl["kubectl / Admin Workstation"]
    subgraph cp["Control Plane"]
        api["kube-apiserver"]
        etcd[("etcd")]
        sched["kube-scheduler"]
        cm["kube-controller-manager"]
    end
    subgraph nodes["Worker Nodes (containerd)"]
        cni["Cilium CNI + LB IP Pool"]
        sc["local-path StorageClass"]
        ca["/etc/containerd/certs.d/<registry>/ca.crt"]
    end
    kubectl --> api
    api --> etcd
    api --> sched
    api --> cm
    api --> nodes
```

## Files in this step

| File | Category | Purpose |
|---|---|---|
| [`manifests/local-path-storage.yaml`](manifests/local-path-storage.yaml) | Local Storage | Rancher `local-path` dynamic StorageClass provisioner for single-node / fast local disk PVCs |
| [`values/longhorn-values.yaml`](values/longhorn-values.yaml) | Distributed Storage | Helm values for **Rancher Longhorn** replicated block & RWX storage on bare-metal nodes |
| [`manifests/longhorn-storageclass.yaml`](manifests/longhorn-storageclass.yaml) | Distributed Storage | `longhorn-replicated` (`Retain`), `longhorn-rwx` (NFS), and daily snapshot `RecurringJob` |
| [`manifests/cilium-ip-pool.yaml`](manifests/cilium-ip-pool.yaml) | Bare-Metal LB | Cilium `CiliumLoadBalancerIPPool` allocating a private LAN IP range for `LoadBalancer` Services |
| [`manifests/cilium-l2-announcement.yaml`](manifests/cilium-l2-announcement.yaml) | Bare-Metal LB | Cilium `CiliumL2AnnouncementPolicy` advertising LoadBalancer IPs via ARP/NDP on LAN NICs |
| [`manifests/cert-manager-issuers.yaml`](manifests/cert-manager-issuers.yaml) | Internal TLS / PKI | Self-signed bootstrap + internal Root CA `ClusterIssuer` (`internal-ca-issuer`) for on-prem HTTPS |
| [`manifests/limitrange-resourcequota.yaml`](manifests/limitrange-resourcequota.yaml) | Namespace Guardrails | `ResourceQuota` and `LimitRange` protecting on-prem nodes from noisy-neighbor workloads |
| [`scripts/trust-harbor-ca.sh`](scripts/trust-harbor-ca.sh) | Registry Trust | Node-level script configuring `containerd` to trust a private Harbor registry CA |

## 1.1 Verify control plane & node health (CKA essentials)

```bash
kubectl config current-context
kubectl cluster-info
kubectl get nodes -o wide
kubectl get --raw /readyz?verbose
kubectl get pods -n kube-system
kubectl get storageclass
```

Key checks:
- Every node reports `Ready` and shows its expected `containerd` runtime version.
- `CoreDNS` and CNI pods (`cilium`) are `Running`.
- A default `StorageClass` exists (for example `local-path` or `longhorn`).

## 1.2 Storage options — Local disk vs Longhorn distributed storage

On-prem Kubernetes typically uses **two tiers of storage**:
- **`local-path`** (fast, simple, single-node local disk; data is tied to one node).
- **`Longhorn`** (replicated block storage across worker nodes, snapshots, backups to S3/NFS, volume expansion, and `ReadWriteMany` via NFS).

### Option A: `local-path` (`manifests/local-path-storage.yaml`)

Review [`manifests/local-path-storage.yaml`](manifests/local-path-storage.yaml) before applying:
- Creates namespace `local-path-storage`, RBAC, Deployment, ConfigMap, and StorageClass `local-path` (`WaitForFirstConsumer`).

```bash
# Only apply if your cluster does not already have a local-path StorageClass
kubectl apply -f 01-cluster-foundation/manifests/local-path-storage.yaml
kubectl get storageclass
```

### Option B: Longhorn replicated storage (`values/longhorn-values.yaml`, `manifests/longhorn-storageclass.yaml`)

1. Install prerequisites on **every worker node**:

```bash
# Ubuntu/Debian example (adjust for RHEL/Rocky)
sudo apt-get update && sudo apt-get install -y open-iscsi nfs-common
sudo systemctl enable --now iscsid
```

2. Install Longhorn with Helm using [`values/longhorn-values.yaml`](values/longhorn-values.yaml):

```bash
helm repo add longhorn https://charts.longhorn.io
helm repo update
helm upgrade --install longhorn longhorn/longhorn \
  -n longhorn-system --create-namespace \
  --version 1.8.1 \
  -f 01-cluster-foundation/values/longhorn-values.yaml
kubectl -n longhorn-system rollout status deploy/longhorn-ui --timeout=5m
```

3. Apply the custom StorageClasses (`longhorn-replicated` with `reclaimPolicy: Retain`, `longhorn-rwx`) and the daily snapshot `RecurringJob`:

```bash
kubectl apply -f 01-cluster-foundation/manifests/longhorn-storageclass.yaml
kubectl get storageclass
kubectl -n longhorn-system get recurringjobs
```

4. Access the Longhorn UI locally:

```bash
kubectl -n longhorn-system port-forward svc/longhorn-frontend 8082:80
# open http://localhost:8082
```

## 1.3 Bare-metal LoadBalancer — Cilium IP pool & L2 announcements

On bare-metal clusters using Cilium, `Service` objects of `type: LoadBalancer`
stay `<pending>` without an IP pool, and LAN clients cannot reach the assigned
IP without L2/ARP (or BGP) announcement.

1. Review [`manifests/cilium-ip-pool.yaml`](manifests/cilium-ip-pool.yaml) and **adjust `spec.blocks`** to an unused range on your LAN.
2. Review [`manifests/cilium-l2-announcement.yaml`](manifests/cilium-l2-announcement.yaml) and **adjust `spec.interfaces`** to match your worker node NICs (`ip -br link`).

```bash
kubectl apply -f 01-cluster-foundation/manifests/cilium-ip-pool.yaml
kubectl apply -f 01-cluster-foundation/manifests/cilium-l2-announcement.yaml
kubectl get ciliumloadbalancerippool,ciliuml2announcementpolicy
```

## 1.4 Internal TLS / PKI — `cert-manager` (`manifests/cert-manager-issuers.yaml`)

For a self-functioning on-prem platform with automatic HTTPS on every Gateway
and Ingress (without needing public DNS or external internet access), install
`cert-manager` and bootstrap an internal Root CA `ClusterIssuer`:

```bash
# 1. Install cert-manager with CRDs
helm repo add jetstack https://charts.jetstack.io
helm repo update
helm upgrade --install cert-manager jetstack/cert-manager \
  -n cert-manager --create-namespace \
  --version v1.17.1 \
  --set crds.enabled=true

# 2. Bootstrap selfsigned-bootstrap -> internal-root-ca -> internal-ca-issuer
kubectl apply -f 01-cluster-foundation/manifests/cert-manager-issuers.yaml
kubectl get clusterissuer
kubectl -n cert-manager get certificate internal-root-ca
```

To trust this Root CA on your laptop/browser:

```bash
kubectl -n cert-manager get secret internal-root-ca-secret \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > kubernetes-lab-root-ca.crt
```

## 1.5 Namespace guardrails — Quota & LimitRange (`manifests/limitrange-resourcequota.yaml`)

Protect shared on-prem nodes by capping total namespace CPU/RAM/PVC usage and
assigning default container requests/limits when a developer omits them (in
[Step 04](../04-policy-kyverno/README.md), Kyverno automates this for every new
self-service namespace):

```bash
# Apply after the observability namespace exists (Step 02)
kubectl apply -f 01-cluster-foundation/manifests/limitrange-resourcequota.yaml
kubectl describe resourcequota,limitrange -n observability
```

## 1.6 Private registry CA trust (`scripts/trust-harbor-ca.sh`)

Nodes pull container images through `containerd`, not your workstation's Docker
daemon. If you host images in a private Harbor registry with a private CA, each
node must trust that CA to avoid `x509: certificate signed by unknown authority`.

```bash
# 1. Extract the Harbor CA on your workstation
kubectl get secret -n harbor harbor-ingress \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > harbor-ca.crt

# 2. Copy harbor-ca.crt and 01-cluster-foundation/scripts/trust-harbor-ca.sh to every node, then run:
sudo REGISTRY=10.20.30.160 ./trust-harbor-ca.sh harbor-ca.crt
```

## Next step

Proceed to [Step 02 — Core App (`otel-shop`), Workloads, Networking, Storage, Scaling & RBAC](../02-core-app/README.md).
