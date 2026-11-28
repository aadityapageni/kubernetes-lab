# Step 04 — Scheduling, Affinity, Taints, Quotas, Autoscaling & PDB

**Applies to:** `CKA` (Workloads & Scheduling — 15%) · `CKAD` (Requests/Limits/Quotas — 25% domain)

Understand exactly how `kube-scheduler` places Pods on nodes, how to constrain
or repel workloads, how to protect cluster capacity with quotas/limits/QoS, and
how to autoscale workloads safely.

---

## 4.1 How `kube-scheduler` places a Pod

1. **Filtering (Predicates):** Eliminates nodes that fail CPU/RAM requests, `nodeSelector`, required `nodeAffinity`, un-tolerated taints, or `hostPort` conflicts. If 0 nodes pass → Pod stays `Pending`.
2. **Scoring (Priorities):** Ranks remaining nodes using preferred affinity, `topologySpreadConstraints`, and resource balance.
3. **Binding:** Writes `spec.nodeName` to the Pod object.

### Bypassing the scheduler
- **Manual scheduling:** Set `spec.nodeName: worker-1` directly in the Pod spec (works even if `kube-scheduler` is down!).
- **Static Pods:** YAML files placed in the node's `staticPodPath` (`/etc/kubernetes/manifests`, configured in `/var/lib/kubelet/config.yaml`) are launched directly by `kubelet`. `kubelet` creates a read-only **mirror Pod** in the API server named `<pod>-<nodename>`. To delete or modify a Static Pod, you MUST edit or remove the YAML file on that node!

---

## 4.2 Taints & Tolerations vs Node Affinity (Classic Exam Trap!)

| Mechanism | Direction | What it guarantees |
|---|---|---|
| **Taints & Tolerations** | Node **repels** Pods that lack a matching toleration | Prevents non-matching Pods from landing on a tainted node — does **NOT** force a tolerating Pod onto that node! |
| **Node Selector / Node Affinity** | Pod **attracts** itself to labeled nodes | Guarantees the Pod lands on a matching node — does **NOT** stop other Pods from landing there! |
| **Both combined** | Taint the node + add matching Toleration AND `nodeAffinity` | **Dedicated node:** ONLY this team/workload runs on this node, and it ALWAYS runs there! |

### Taint effects
- `NoSchedule`: new Pods without toleration are not scheduled (existing Pods stay).
- `PreferNoSchedule`: soft preference to avoid the node.
- `NoExecute`: new Pods not scheduled AND existing non-tolerating Pods are **evicted** (tolerating Pods can set `tolerationSeconds` before eviction).

```bash
# Add / remove a taint
kubectl taint nodes worker-1 dedicated=apps:NoSchedule
kubectl taint nodes worker-1 dedicated=apps:NoSchedule-

# Label a node for nodeSelector / nodeAffinity
kubectl label nodes worker-1 disktype=ssd
kubectl label nodes worker-1 disktype-
```

---

## 4.3 `nodeAffinity`, `podAntiAffinity` & `topologySpreadConstraints`

- **`nodeAffinity` operators:** `In`, `NotIn`, `Exists`, `DoesNotExist`, `Gt`, `Lt`.
  - `requiredDuringSchedulingIgnoredDuringExecution`: hard rule.
  - `preferredDuringSchedulingIgnoredDuringExecution`: soft rule (`weight: 1..100`).
- **`podAffinity` / `podAntiAffinity`:** Co-locate or spread Pods relative to *other Pods* based on `topologyKey` (e.g. `kubernetes.io/hostname` or `topology.kubernetes.io/zone`).
- **`topologySpreadConstraints`:** Evenly distribute replicas across nodes/zones (`maxSkew: 1`, `whenUnsatisfiable: DoNotSchedule | ScheduleAnyway`).

---

## 4.4 Resources, QoS Classes, `LimitRange` & `ResourceQuota`

### Pod QoS Classes (decides OOM eviction order!)
1. **`Guaranteed`** *(evicted LAST)*: Every container sets `requests.cpu == limits.cpu` AND `requests.memory == limits.memory`.
2. **`Burstable`** *(evicted second)*: At least one container sets a request or limit, not meeting `Guaranteed`.
3. **`BestEffort`** *(evicted FIRST)*: Zero requests and zero limits on all containers.

### `LimitRange` vs `ResourceQuota`
- **`LimitRange`** (per-container / per-pod defaults & min/max bounds): auto-injects `default` limits and `defaultRequest` into containers that omit them.
- **`ResourceQuota`** (namespace-wide totals): once a `ResourceQuota` specifies `requests.cpu`/`limits.memory`, **every Pod created in that namespace MUST declare requests/limits** (either explicitly or via a `LimitRange`), otherwise admission rejects the Pod!

---

## 4.5 Workload Autoscaling (HPA v2, VPA) & `PodDisruptionBudget`

- **HPA (`autoscaling/v2`):** Scales Deployment/StatefulSet replicas based on CPU/memory/custom metrics. **Requires `metrics-server` AND CPU/memory `requests` on the target Pod!**
  ```bash
  kubectl autoscale deploy web-ha --cpu-percent=70 --min=2 --max=5 -n exam-sched
  kubectl get hpa -n exam-sched
  ```
- **VPA:** Recommends or updates container requests (`updatePolicy.updateMode: Off | Initial | Recreate | Auto`). Never combine CPU-based HPA and `Auto` VPA on the same metric for the same Deployment.
- **PodDisruptionBudget (`policy/v1`):** Protects availability during voluntary disruptions (`kubectl drain`, upgrades). Set `minAvailable` or `maxUnavailable` (never both).

---

## Step 04 Practice Drill

Manifest: [`manifests/scheduling-and-scaling.yaml`](manifests/scheduling-and-scaling.yaml) (creates `exam-sched` with `ResourceQuota`, `LimitRange`, `PriorityClass`, HA Deployment with `tolerations` + `nodeAffinity` + `podAntiAffinity` + `topologySpreadConstraints`, `DaemonSet`, `HPA`, and `PDB`).

```bash
kubectl apply -f cka-ckad-cks-study/04-scheduling-and-autoscaling/manifests/scheduling-and-scaling.yaml
kubectl get all,hpa,pdb,quota,limitrange -n exam-sched
kubectl get priorityclass exam-high-priority

# Verify Pod QoS class
kubectl get pods -n exam-sched -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass,NODE:.spec.nodeName

# Cleanup
kubectl delete namespace exam-sched --ignore-not-found
kubectl delete priorityclass exam-high-priority --ignore-not-found
```

---

**Next step:** [Step 05 — Configuration, Secrets, Storage & `etcd` Encryption at Rest](../05-config-secrets-and-storage/README.md)
