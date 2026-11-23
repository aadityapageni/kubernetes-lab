# Step 0 — Cluster Foundation & CKA Readiness

Before deploying workloads, observability, or GitOps controllers, verify the
cluster control plane, networking, storage provisioner, and container runtime
registry trust.

> **Note:** All manifests in this lab are prepared for you to review and apply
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

| File | Purpose |
|---|---|
| [`local-path-storage.yaml`](local-path-storage.yaml) | Rancher `local-path` dynamic StorageClass provisioner for `ReadWriteOnce` PVCs on single/lab nodes |
| [`cilium-ip-pool.yaml`](cilium-ip-pool.yaml) | Cilium `CiliumLoadBalancerIPPool` example allocating a private IP range for `Service` type `LoadBalancer` |
| [`trust-harbor-ca.sh`](trust-harbor-ca.sh) | Node-level script configuring `containerd` to trust a private Harbor registry CA |

## 0.1 Verify control plane & node health (CKA essentials)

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
- A default `StorageClass` exists (for example `local-path`).

## 0.2 StorageClass (`local-path-storage.yaml`)

Kubernetes `PersistentVolumeClaim`s need a provisioner to dynamically create
`PersistentVolume`s. In bare-metal or VM labs without cloud block storage,
`local-path-provisioner` creates host directories under `/opt/local-path-provisioner`
on the node where the Pod is scheduled (`WaitForFirstConsumer`).

Review [`local-path-storage.yaml`](local-path-storage.yaml) before applying:
- Creates namespace `local-path-storage`, `ServiceAccount`, `ClusterRole`/`ClusterRoleBinding`, `Deployment`, `ConfigMap`, and `StorageClass` named `local-path`.
- **Lab caveat:** Data lives on a single node's local disk. If that node is lost, the volume is lost.

```bash
# Only apply if your cluster does not already have a default StorageClass
kubectl apply -f labs/00-cluster-foundation/local-path-storage.yaml
kubectl get storageclass
```

## 0.3 Cilium LoadBalancer IP pool (`cilium-ip-pool.yaml`)

On bare-metal clusters using Cilium, `Service` objects of `type: LoadBalancer`
stay `<pending>` unless an IP pool is configured.

Review [`cilium-ip-pool.yaml`](cilium-ip-pool.yaml) and **adjust the IP range**
to match an unused subnet on your own LAN before applying:

```bash
# Only apply on a Cilium cluster after adjusting spec.blocks
kubectl apply -f labs/00-cluster-foundation/cilium-ip-pool.yaml
kubectl get ciliumloadbalancerippool
```

## 0.4 Private registry CA trust (`trust-harbor-ca.sh`)

Nodes pull container images through `containerd`, not your workstation's Docker
daemon. If you host images in a private Harbor registry with a private CA, each
node must trust that CA to avoid `x509: certificate signed by unknown authority`.

```bash
# 1. Extract the Harbor CA on your workstation
kubectl get secret -n harbor harbor-ingress \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > harbor-ca.crt

# 2. Copy harbor-ca.crt and trust-harbor-ca.sh to every node, then run:
sudo REGISTRY=10.20.30.160 ./trust-harbor-ca.sh harbor-ca.crt
```

## Next step

Proceed to [Step 1 — Workloads, Networking, Storage, Scaling & RBAC](../01-workloads-networking-storage/README.md).
