# Step 03 — Workloads, Container Images, Multi-Container Patterns & Probes

**Applies to:** `CKAD` (40%+ across Design/Deployment/Observability) · `CKA` (Workloads) · `CKS` (Minimal Base Images)

Master container image construction & hardening, choosing the right Kubernetes
workload controller, multi-container Pod design patterns (including native
sidecars), zero-downtime rollout strategies (RollingUpdate, Blue/Green, Canary),
probes, and API deprecations.

---

## 3.1 OCI Container Images & Multi-Stage Hardened Dockerfiles

Tested in **CKAD** (build/modify/save OCI images) and **CKS** (minimize base image footprint):

```dockerfile
# Multi-stage build: compiler/tools stay in builder, runtime uses minimal distroless/alpine non-root
FROM golang:1.24-alpine AS builder
WORKDIR /src
COPY . .
RUN CGO_ENABLED=0 GOOS=linux go build -o /out/server .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=builder /out/server /server
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/server"]
```

Essential CLI commands (`docker` or `podman`):

```bash
docker build -t my-app:1.0.0 .
docker tag my-app:1.0.0 registry.local/team/my-app:1.0.0
docker save -o /tmp/my-app.tar my-app:1.0.0         # OCI/Docker tarball (common CKAD task!)
docker inspect --format='{{.Config.User}}' my-app:1.0.0
```

> **Exam tip — `command` vs `args` in Kubernetes vs Dockerfile:**
> - K8s `command:` overrides Dockerfile `ENTRYPOINT`.
> - K8s `args:` overrides Dockerfile `CMD`.

---

## 3.2 Choosing the Right Workload Controller

| Controller | When to use | Key exam fields |
|---|---|---|
| **Pod** | Ephemeral single-instance debugging or static control-plane pod | `restartPolicy: Always\|OnFailure\|Never` |
| **Deployment** | Stateless apps needing scaling, rolling updates & rollbacks | `strategy.type`, `maxSurge`, `maxUnavailable`, `revisionHistoryLimit` |
| **StatefulSet** | Stateful apps needing stable DNS (`pod-0.svc`), ordered rollouts, per-pod PVCs | `serviceName` (headless Service `clusterIP: None`), `volumeClaimTemplates` |
| **DaemonSet** | One Pod per node (log shippers, node-exporter, CNI, Falco) | Tolerations for control-plane taint if needed |
| **Job** | Run-to-completion batch tasks | `completions`, `parallelism`, `backoffLimit`, `activeDeadlineSeconds`, `ttlSecondsAfterFinished`, `restartPolicy: Never\|OnFailure` |
| **CronJob** | Scheduled recurring Jobs | `schedule` (`m h dom mon dow`), `concurrencyPolicy` (`Allow\|Forbid\|Replace`), `startingDeadlineSeconds`, `successfulJobsHistoryLimit`, `failedJobsHistoryLimit` |

---

## 3.3 Multi-Container Pod Patterns

All containers in a Pod share the **same network namespace (`localhost`)**, IPC
namespace, and mounted **Volumes** (`emptyDir`).

| Pattern | Mechanism | Example |
|---|---|---|
| **Init Container** | `spec.initContainers` (runs sequentially to completion *before* app containers start) | Wait for DB DNS, render config file, run DB migration |
| **Native Sidecar** *(K8s >= 1.29)* | `spec.initContainers` with **`restartPolicy: Always`** | Starts *before* main app, stays running alongside it, terminates cleanly when a Job finishes! |
| **Classic Sidecar** | Second container in `spec.containers` sharing `emptyDir` | Log shipper (`tail -F`), Envoy proxy |
| **Adapter / Ambassador** | Second container transforming output or proxying `localhost:<port>` to upstream | Format legacy logs to JSON, local DB connection pooler |

See [`manifests/01-workload-patterns.yaml`](manifests/01-workload-patterns.yaml) for a runnable example combining `initContainer` + native sidecar + `StatefulSet` + headless Service.

---

## 3.4 Deployment Strategies, Rollouts & Rollbacks

```bash
# Update image & record change-cause annotation
kubectl set image deploy/api-stable app=nginx:1.27.4-alpine -n exam-workloads
kubectl annotate deploy/api-stable kubernetes.io/change-cause="Upgrade nginx to 1.27.4" -n exam-workloads

# Monitor, inspect history, pause/resume, and roll back
kubectl rollout status deploy/api-stable -n exam-workloads
kubectl rollout history deploy/api-stable -n exam-workloads
kubectl rollout history deploy/api-stable --revision=1 -n exam-workloads
kubectl rollout pause deploy/api-stable -n exam-workloads
kubectl rollout resume deploy/api-stable -n exam-workloads
kubectl rollout undo deploy/api-stable -n exam-workloads
kubectl rollout undo deploy/api-stable --to-revision=1 -n exam-workloads
```

### Blue/Green vs Canary (CKAD favorite!)
- **Blue/Green:** Run two Deployments (`version: blue`, `version: green`). Verify green, then switch the Service selector:
  ```bash
  kubectl patch svc demo-api -n exam-workloads -p '{"spec":{"selector":{"app":"demo-api","version":"green"}}}'
  ```
- **Native Canary (exact replica math!):** Both Deployments share label `app: demo-api` (matched by the Service) and differ by `track: stable` vs `track: canary`.
  - Want **20% canary** with 5 total pods? Set `stable` = 4 replicas, `canary` = 1 replica (`1 / (4 + 1) = 20%`).
  - Want exact weights without replica math? Use Gateway API `HTTPRoute` `weight:` (Step 06).

See [`manifests/02-canary-and-jobs.yaml`](manifests/02-canary-and-jobs.yaml).

---

## 3.5 Probes & Health Checks (Know the exact failure behavior!)

| Probe | When it runs | What happens on failure | Typical use |
|---|---|---|---|
| **`startupProbe`** | At container start (blocks liveness & readiness until it succeeds) | Container is **killed & restarted** | Slow-starting JVM / ML apps |
| **`readinessProbe`** | Continuously after startup | Pod IP is **removed from Service Endpoints** (NO restart!) | Wait until cache/DB warm, drain during overload |
| **`livenessProbe`** | Continuously after startup | Container is **killed & restarted** | Recover from deadlocks/hung processes |

Four probe handlers: `httpGet` (200–399 = OK), `tcpSocket`, `exec` (exit 0 = OK), `grpc`.
Key tuning knobs: `initialDelaySeconds`, `periodSeconds`, `timeoutSeconds`, `successThreshold`, `failureThreshold`.

---

## 3.6 API Deprecations (CKAD competency)

Always verify the cluster's supported API group/version before writing or
migrating legacy manifests:

```bash
kubectl api-resources                  # shows exact GROUP/VERSION for every Kind
kubectl api-versions                   # lists all enabled group/versions
kubectl explain ingress --api-version=networking.k8s.io/v1
```

Common legacy → current migrations to recognize immediately:
- `extensions/v1beta1` or `networking.k8s.io/v1beta1` `Ingress` → **`networking.k8s.io/v1`** (uses `pathType: Prefix|Exact`, `backend.service.name`, `backend.service.port.number`)
- `batch/v1beta1` `CronJob` → **`batch/v1`**
- `policy/v1beta1` `PodDisruptionBudget` → **`policy/v1`**
- `autoscaling/v2beta2` `HorizontalPodAutoscaler` → **`autoscaling/v2`**
- `PodSecurityPolicy` (removed in K8s 1.25) → **Pod Security Admission** namespace labels (Step 09)

---

## Step 03 Practice Drills

```bash
# 1. Apply workload patterns (initContainer, native sidecar, probes, StatefulSet)
kubectl apply -f cka-ckad-cks-study/03-workloads-images-and-patterns/manifests/01-workload-patterns.yaml
kubectl get all -n exam-workloads
kubectl logs -n exam-workloads deploy/multi-container-app -c log-sidecar --tail=10

# 2. Apply Canary Deployments + parallel Job + CronJob
kubectl apply -f cka-ckad-cks-study/03-workloads-images-and-patterns/manifests/02-canary-and-jobs.yaml
kubectl get endpoints demo-api -n exam-workloads   # verify stable + canary pods both in Endpoints!
kubectl create job --from=cronjob/exam-heartbeat manual-hb-1 -n exam-workloads
kubectl logs -n exam-workloads job/manual-hb-1

# 3. Cleanup
kubectl delete namespace exam-workloads --ignore-not-found
```

---

**Next step:** [Step 04 — Scheduling, Affinity, Taints, Quotas & Autoscaling](../04-scheduling-and-autoscaling/README.md)
