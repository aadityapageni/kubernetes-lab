# Step 1 — Core CKA: Workloads, Networking, Storage, Scaling & RBAC

This step practices the core CKA domains against the four-service `otel-shop`
application (`k8s/`): Deployments, Services, Probes, ConfigMaps/Secrets,
Ingress, PVCs/Jobs, HPA/VPA, and least-privilege RBAC.

> **Reference:** For the full 24-concept checklist, also see
> [`../../docs/KUBERNETES_UNIVERSE.md`](../../docs/KUBERNETES_UNIVERSE.md).

## Architecture

```mermaid
flowchart LR
    user(["Client / curl"]) --> ing["Ingress (frontend)"]
    ing --> fe["Service: frontend :8080"]
    fe --> co["Service: checkout :8080"]
    co --> inv["Service: inventory :8080"]
    co --> pay["Service: payment :8080"]

    hpa["HPA (CPU 70%)"] -. scales .-> fe
    vpa["VPA (Off / recommend)"] -. observes .-> co
    job["Job: storage-demo"] --> pvc["PVC: lab-storage-demo"]
    sa["ServiceAccount: lab-reader"] --> role["Role: pod-reader"]
```

## Files in this step

| File | CKA Domain | Purpose |
|---|---|---|
| [`../../k8s/`](../../k8s) | Workloads & Config | Base Kustomize app (`00-namespace.yaml`, `01-config.yaml`, `01-jaeger.yaml`, `02-apps.yaml`) |
| [`ingress.yaml`](ingress.yaml) | Networking | Routes HTTP host traffic to `frontend:8080` (requires an Ingress controller) |
| [`claim-and-job.yaml`](claim-and-job.yaml) | Storage | Creates a `local-path` PVC (`lab-storage-demo`) and a `Job` that writes & reads a file |
| [`hpa.yaml`](hpa.yaml) | Scaling | `HorizontalPodAutoscaler` scaling `frontend` from 1 to 4 replicas at 70% CPU (requires Metrics Server) |
| [`vpa.yaml`](vpa.yaml) | Scaling | `VerticalPodAutoscaler` in `Off` mode recommending CPU/memory for `checkout` (requires VPA add-on) |
| [`rbac.yaml`](rbac.yaml) | Security | Least-privilege `ServiceAccount`, `Role` (`get/list/watch` pods only), and `RoleBinding` |

## 1.1 Inspect and deploy the base app (`k8s/`)

Render the Kustomize base first to inspect every Deployment, Probe, Service,
and ConfigMap:

```bash
kubectl kustomize k8s
```

When ready to deploy with an immutable image digest:

```bash
bash scripts/deploy.sh '<registry>/otel-shop@sha256:<64-char-digest>'
kubectl get deploy,pods,svc,cm -n observability -o wide
```

## 1.2 Networking — Ingress (`ingress.yaml`)

Check your cluster's `IngressClass` (`kubectl get ingressclass`), update
`ingressClassName` and `host` in [`ingress.yaml`](ingress.yaml), then apply:

```bash
kubectl apply -f labs/01-workloads-networking-storage/ingress.yaml
kubectl describe ingress frontend -n observability
```

## 1.3 Storage — PVC & Job (`claim-and-job.yaml`)

Verifies dynamic provisioning (`PVC` → `StorageClass` → `PV`) and Pod volume
mounting:

```bash
kubectl apply -f labs/01-workloads-networking-storage/claim-and-job.yaml
kubectl wait -n observability --for=condition=complete job/storage-demo --timeout=180s
kubectl get pvc,pv -n observability
kubectl logs -n observability job/storage-demo
```

## 1.4 Scaling — HPA & VPA (`hpa.yaml`, `vpa.yaml`)

- **HPA** requires `metrics-server` and CPU requests on `frontend`:

```bash
kubectl apply -f labs/01-workloads-networking-storage/hpa.yaml
kubectl get hpa -n observability
kubectl top pods -n observability
```

- **VPA** requires the VPA CRDs and recommender controller. `updateMode: "Off"`
  only computes recommendations without evicting Pods:

```bash
kubectl apply -f labs/01-workloads-networking-storage/vpa.yaml
kubectl describe vpa checkout-recommendations -n observability
```

## 1.5 Security — RBAC (`rbac.yaml`)

Practice least-privilege permissions and verify with `kubectl auth can-i`:

```bash
kubectl apply -f labs/01-workloads-networking-storage/rbac.yaml
kubectl auth can-i list pods -n observability \
  --as=system:serviceaccount:observability:lab-reader
# Expected: yes

kubectl auth can-i get secrets -n observability \
  --as=system:serviceaccount:observability:lab-reader
# Expected: no
```

## Next step

Proceed to [Step 2 — Manual-First Observability Stack](../02-observability-manual/README.md).
