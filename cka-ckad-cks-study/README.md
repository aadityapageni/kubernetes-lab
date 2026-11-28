# All-in-One CKA / CKAD / CKS Mastery Course (Standalone, Step-by-Step)

One unified, completely self-contained **12-step progressive study course**
designed to help you pass **all three** CNCF Kubernetes performance-based
certifications (**CKAD**, **CKA**, and **CKS**) without duplicating effort or
studying three disconnected silos.

Every guide, runnable Kubernetes manifest, helper script, and full 20-task
timed mock exam lives inside `cka-ckad-cks-study/` with **zero dependency** on
the numbered on-prem platform track (`01`–`07`) or `ai-rag-platform/`.

> **Curriculum accuracy:** Aligned to the official Linux Foundation / CNCF
> curricula (Kubernetes **v1.37** exam baseline, including CKA's 2025+ Gateway
> API, Helm/Kustomize & CRDs/Operators update, CKAD's native sidecar &
> security updates, and CKS's Cilium/Istio pod-to-pod mTLS, `bom` SPDX SBOM,
> Trivy, Falco, AppArmor/Seccomp, PSA & Audit Log competencies).

---

## Step-by-step unified learning path (`01` → `12`)

Follow the folders in exact order. Learn each concept **once** from
developer, administrator, and security perspectives together:

| Step | Module | Exams Covered | What You Master |
|---|---|---|---|
| **01** | [`01-exam-setup-and-speed/`](01-exam-setup-and-speed/README.md) | `CKA` · `CKAD` · `CKS` | First-30s shell setup (`k`, `$do`, `$now`), Vim 2-space YAML, context switching, imperative generators, `kubectl explain`, JSONPath/`custom-columns`, patching |
| **02** | [`02-cluster-architecture-and-lifecycle/`](02-cluster-architecture-and-lifecycle/README.md) | `CKA` · `CKS` | Control plane & static pods, CRI/CNI/CSI, Linux prep, `kubeadm` HA & minor-version upgrades, PKI certs, `etcd` backup & restore, binary checksum verification |
| **03** | [`03-workloads-images-and-patterns/`](03-workloads-images-and-patterns/README.md) | `CKAD` · `CKA` · `CKS` | Hardened multi-stage OCI images, Deployments/StatefulSets/DaemonSets/Jobs/CronJobs, initContainers & native sidecars, RollingUpdate/Blue-Green/Canary, probes, API deprecations |
| **04** | [`04-scheduling-and-autoscaling/`](04-scheduling-and-autoscaling/README.md) | `CKA` · `CKAD` | `kube-scheduler`, Static Pods, `nodeSelector`, `nodeAffinity`, `podAntiAffinity`, `topologySpreadConstraints`, Taints/Tolerations, `PriorityClass`, QoS, Quotas/LimitRanges, HPA v2/VPA, PDB |
| **05** | [`05-config-secrets-and-storage/`](05-config-secrets-and-storage/README.md) | `CKA` · `CKAD` · `CKS` | ConfigMaps/Secrets (`env`, `envFrom`, files, `subPath`, `projected`), `emptyDir`/`hostPath`/PV/PVC/`StorageClass` (`WaitForFirstConsumer`, reclaim, expansion), **`etcd` EncryptionConfiguration at rest** |
| **06** | [`06-networking-gateway-and-mesh-tls/`](06-networking-gateway-and-mesh-tls/README.md) | `CKA` · `CKAD` · `CKS` | Services/Endpoints/CoreDNS, Ingress + TLS + NGINX annotations, **Gateway API** (`Gateway`/`HTTPRoute`/`ReferenceGrant`), zero-trust `NetworkPolicy` (AND vs OR + metadata block), **Cilium & Istio STRICT mTLS** |
| **07** | [`07-packaging-and-extensibility/`](07-packaging-and-extensibility/README.md) | `CKA` · `CKAD` · `CKS` | **Helm v3** lifecycle (`show values`, `template`, `upgrade`, `rollback`), **Kustomize** overlays/generators/patches, CRDs & Operators, native CEL `ValidatingAdmissionPolicy` |
| **08** | [`08-authn-authz-and-cluster-hardening/`](08-authn-authz-and-cluster-hardening/README.md) | `CKA` · `CKAD` · `CKS` | X.509 CSR user onboarding, least-privilege RBAC & `auth can-i`, ServiceAccount hardening, **CIS `kube-bench`** (`kube-apiserver`/`kubelet`/`etcd`), Linux OS surface, **AppArmor & Seccomp** |
| **09** | [`09-workload-isolation-and-supply-chain/`](09-workload-isolation-and-supply-chain/README.md) | `CKS` · `CKAD` | **Pod Security Admission (`restricted`)**, capabilities, **`RuntimeClass` (gVisor/Kata)**, distroless images & digests, **`bom` SPDX SBOM**, **Trivy / Kubesec / KubeLinter**, Cosign, **`ImagePolicyWebhook`** |
| **10** | [`10-observability-audit-and-runtime-sec/`](10-observability-audit-and-runtime-sec/README.md) | `CKS` · `CKAD` · `CKA` | `kubectl top`, logs, `kubectl debug`, **Kubernetes API Audit Logging** (`audit.k8s.io/v1` + `jq`), **Falco** behavioral rules & custom overrides, runtime immutability & live attack forensics |
| **11** | [`11-troubleshooting-mastery/`](11-troubleshooting-mastery/README.md) | `CKA` · `CKAD` · `CKS` | Deterministic decision trees for crashed control planes (`crictl`), `NotReady` nodes, every Pod failure status, broken Services/DNS/NetworkPolicies/Gateways, and security misconfigurations |
| **12** | [`12-full-mock-exams/`](12-full-mock-exams/README.md) | `CKA` · `CKAD` · `CKS` | **20-task / 100-point / 120-minute unified timed mock exam** ([tasks](12-full-mock-exams/01-mock-exam-tasks.md)) + complete verified step-by-step solutions ([solutions](12-full-mock-exams/02-mock-exam-solutions.md)) |

---

## Official exam specs, domain weights & allowed documentation

| Exam | Duration | Pass Score | K8s Version | Prerequisite | Official Domain Weights |
|---|---|---|---|---|---|
| **CKAD** | 2 hours | 66% | v1.37 | None | Environment/Config/Security **25%** · Design & Build **20%** · Deployment **20%** · Services & Networking **20%** · Observability & Maintenance **15%** |
| **CKA** | 2 hours | 66% | v1.37 | None | Troubleshooting **30%** · Cluster Architecture/Install/Config **25%** · Services & Networking **20%** · Workloads & Scheduling **15%** · Storage **10%** |
| **CKS** | 2 hours | 67% | v1.37 | Active **CKA** | Minimize Microservice Vulnerabilities **20%** · Supply Chain Security **20%** · Monitoring/Logging/Runtime **20%** · Cluster Setup **15%** · Cluster Hardening **15%** · System Hardening **10%** |

### Allowed documentation during the exam (official Linux Foundation policy)

- **CKA & CKAD:**
  - `https://kubernetes.io/docs/` and `https://kubernetes.io/blog/`
  - `https://helm.sh/docs/`
  - **CKA only:** `https://gateway-api.sigs.k8s.io/`
- **CKS:**
  - `https://kubernetes.io/docs/` and `https://kubernetes.io/blog/`
  - `https://falco.org/docs/`
  - `https://kubernetes-sigs.github.io/bom/cli-reference/`
  - `https://etcd.io/docs/`
  - `https://kubernetes.github.io/ingress-nginx/user-guide/nginx-configuration/`
  - `https://docs.cilium.io/en/stable`
  - `https://istio.io/latest/docs/`

---

## 100% Curriculum Coverage Matrix

| Official Curriculum Area | Covered In |
|---|---|
| Imperative speed, YAML generation, JSONPath, contexts | [Step 01](01-exam-setup-and-speed/README.md) |
| Linux infra prep, CRI/CNI/CSI, `kubeadm` init/HA/upgrade, PKI certs, `etcd` backup/restore, binary checksums | [Step 02](02-cluster-architecture-and-lifecycle/README.md) |
| OCI images, multi-stage Dockerfile, Deployments, StatefulSets, DaemonSets, Jobs, CronJobs, native sidecars, Blue/Green, Canary, Probes, API deprecations | [Step 03](03-workloads-images-and-patterns/README.md) |
| `kube-scheduler`, Static Pods, Affinity/AntiAffinity, Taints/Tolerations, `TopologySpreadConstraints`, `PriorityClass`, QoS, Quotas, LimitRanges, HPA v2, VPA, PDB | [Step 04](04-scheduling-and-autoscaling/README.md) |
| ConfigMaps, Secrets, Projected Volumes, PV/PVC/StorageClasses/Expansion, `etcd` `EncryptionConfiguration` | [Step 05](05-config-secrets-and-storage/README.md) |
| Services, Endpoints, CoreDNS, Ingress TLS + NGINX annotations, Gateway API, NetworkPolicies (AND/OR + metadata block), Cilium/Istio STRICT mTLS | [Step 06](06-networking-gateway-and-mesh-tls/README.md) |
| Helm v3, Kustomize, CRDs & Operators, native CEL `ValidatingAdmissionPolicy` | [Step 07](07-packaging-and-extensibility/README.md) |
| X.509 CSR onboarding, RBAC, ServiceAccount hardening, CIS `kube-bench`, OS surface, AppArmor & Seccomp | [Step 08](08-authn-authz-and-cluster-hardening/README.md) |
| Pod Security Admission (`restricted`), `RuntimeClass` (gVisor/Kata), distroless/digests, `bom` SBOM, Trivy/Kubesec/KubeLinter, Cosign, `ImagePolicyWebhook` | [Step 09](09-workload-isolation-and-supply-chain/README.md) |
| `kubectl top`/logs/`debug`, Kubernetes API Audit Logging + `jq`, Falco rules/overrides, container immutability, live attack forensics | [Step 10](10-observability-audit-and-runtime-sec/README.md) |
| Control-plane, node, pod, network & security troubleshooting decision trees | [Step 11](11-troubleshooting-mastery/README.md) |
| Full 20-task timed simulation + verified solutions | [Step 12](12-full-mock-exams/README.md) |

---

## Recommended 10-week all-in-one study schedule

| Weeks | Steps | Exam Readiness Milestone |
|---|---|---|
| **Weeks 1–2** | Steps `01` → `03` | Fast `kubectl` muscle memory + full workload/image/probe mastery |
| **Weeks 3–4** | Steps `04` → `07` | Scheduling, storage, Gateway API/Networking, Helm/Kustomize → **Ready for CKAD** |
| **Weeks 5–6** | Re-drill Step `02` + Step `11` + `killer.sh` | `kubeadm` upgrades, `etcd` restore & fast troubleshooting → **Ready for CKA** |
| **Weeks 7–9** | Steps `08` → `10` + `etcd` encryption (`05`) + mTLS (`06`) | Hardening, CIS, PSA, AppArmor/Seccomp, Supply Chain, Audit, Falco |
| **Week 10** | Step `12` timed mock exam + `killer.sh` CKS sessions | Score ≥ 80% in under 2 hours → **Ready for CKS** |

---

## Exam-day tactical rules

1. **Always run the question's `kubectl config use-context <ctx>` command first.**
2. **Never edit a live static pod without backing it up to `/tmp/*.bak` first** (especially `kube-apiserver.yaml` and `etcd.yaml`).
3. **Never write YAML from scratch:** generate with `$do` or copy from official allowed docs, then edit.
4. **Flag slow tasks (>7 min):** collect all fast points first, then return with leftover time.
5. **Verify every single task** (`kubectl get`, `describe`, `logs`, `endpoints`, `auth can-i`, `curl`/`wget` from a throwaway pod, or `crictl ps`).

---

## Optional: Full On-Prem Platform Track

This course is completely self-contained. If you also want to build a full
on-prem Kubernetes platform (Longhorn, Cilium LB/L2, cert-manager, Istio,
Thanos, Kyverno, Argo CD/Flux, Velero), see the separate step-by-step track
starting at [`../01-cluster-foundation/README.md`](../01-cluster-foundation/README.md).
