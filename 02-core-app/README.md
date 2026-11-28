# Step 02 — Core App (`otel-shop`), Workloads, Networking, Storage, Scaling & RBAC

This step builds and deploys the four-service `otel-shop` FastAPI application
(`frontend → checkout → inventory + payment`) and practices core CKA domains:
Deployments, Services, Probes, ConfigMaps/Secrets, Ingress, PVCs/Jobs, HPA/VPA,
and least-privilege RBAC.

> **Reference:** For the full 24-concept checklist, see
> [`../docs/KUBERNETES_UNIVERSE.md`](../docs/KUBERNETES_UNIVERSE.md).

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
    job["Job: storage-demo"] --> pvc["PVC: storage-demo"]
    sa["ServiceAccount: lab-reader"] --> role["Role: lab-pod-reader"]
```

## Folder structure

| Path | Domain | Purpose |
|---|---|---|
| [`app/`](app) | Application | 4-service FastAPI `otel-shop` app (`main.py`, `Dockerfile`, `requirements*.txt`, `tests/`) |
| [`manifests/base/`](manifests/base) | Workloads & Config | Base Kustomize app (`00-namespace.yaml`, `01-config.yaml`, `01-jaeger.yaml`, `02-apps.yaml`, `kustomization.yaml`) |
| [`manifests/extras/ingress.yaml`](manifests/extras/ingress.yaml) | Classic Networking | Ingress routing HTTP host traffic to `frontend:8080` (requires an Ingress controller) |
| [`manifests/extras/gateway-api.yaml`](manifests/extras/gateway-api.yaml) | Modern Gateway API | `Gateway` (HTTP + HTTPS via `cert-manager`) + `HTTPRoute` (HTTPS redirect, path & header routing) |
| [`manifests/extras/istio-traffic.yaml`](manifests/extras/istio-traffic.yaml) | Service Mesh | Istio `Gateway`, `VirtualService` (timeouts/retries), and `DestinationRule` (circuit breaker + subsets) |
| [`manifests/extras/network-policy.yaml`](manifests/extras/network-policy.yaml) | Zero-Trust Network | Default-deny ingress + explicit allow rules (`frontend → checkout → inventory/payment` + metrics) |
| [`manifests/extras/claim-and-job.yaml`](manifests/extras/claim-and-job.yaml) | Storage | Creates a `local-path` PVC (`storage-demo`) and a `Job` that writes & reads a file |
| [`manifests/extras/cronjob-backup.yaml`](manifests/extras/cronjob-backup.yaml) | Scheduled Jobs | Hardened `CronJob` running periodic synthetic `/healthz` & `/readyz` checks |
| [`manifests/extras/hpa.yaml`](manifests/extras/hpa.yaml) | Scaling | `HorizontalPodAutoscaler` scaling `frontend` from 1 to 3 replicas at 70% CPU (requires Metrics Server) |
| [`manifests/extras/vpa.yaml`](manifests/extras/vpa.yaml) | Scaling | `VerticalPodAutoscaler` in `Off` mode recommending CPU/memory for `checkout` (requires VPA add-on) |
| [`manifests/extras/pdb.yaml`](manifests/extras/pdb.yaml) | Availability | `PodDisruptionBudget` (`minAvailable: 1`) protecting `frontend` and `checkout` during node drains |
| [`manifests/extras/rbac.yaml`](manifests/extras/rbac.yaml) | Security | Least-privilege `ServiceAccount`, `Role` (`get/list/watch` pods only), and `RoleBinding` |
| [`scripts/deploy.sh`](scripts/deploy.sh) | Deployment | Deploys `manifests/base` with an immutable image digest and waits for rollouts |

## 2.1 Test, build, and deploy the base app

```bash
# Run unit tests & lint
python3.12 -m venv .venv && . .venv/bin/activate
pip install -r 02-core-app/app/requirements-dev.txt
PYTHONPATH=02-core-app/app pytest -q 02-core-app/app/tests
ruff check 02-core-app/app

# Render the Kustomize base to inspect every Deployment, Probe, Service, and ConfigMap
kubectl kustomize 02-core-app/manifests/base

# Build and push the image, then deploy by immutable digest
podman build -t registry.example.com/otel-shop:1.0.0 02-core-app/app
podman push registry.example.com/otel-shop:1.0.0
bash 02-core-app/scripts/deploy.sh '<registry>/otel-shop@sha256:<64-char-digest>'
kubectl get deploy,pods,svc,cm -n observability -o wide
```

## 2.2 Networking — Ingress, Gateway API & Istio VirtualServices

Pick the ingress/traffic layer installed on your cluster (or practice all three in sequence):

### Option A: Classic Ingress (`manifests/extras/ingress.yaml`)

Check your cluster's `IngressClass` (`kubectl get ingressclass`), update
`ingressClassName` and `host` in [`manifests/extras/ingress.yaml`](manifests/extras/ingress.yaml), then apply:

```bash
kubectl apply -f 02-core-app/manifests/extras/ingress.yaml
kubectl describe ingress frontend -n observability
```

### Option B: Kubernetes Gateway API (`manifests/extras/gateway-api.yaml`)

Gateway API replaces Ingress with role-oriented `Gateway` (platform-owned) and
`HTTPRoute` (app-team-owned) resources. Works with Cilium Gateway API, Envoy
Gateway, NGINX Gateway Fabric, or Istio.

1. Confirm CRDs and your `GatewayClass`:

```bash
kubectl get gatewayclass
```

2. Adjust `gatewayClassName` in [`manifests/extras/gateway-api.yaml`](manifests/extras/gateway-api.yaml) (defaults to `cilium`), ensure `internal-ca-issuer` exists from Step 01.4, and apply:

```bash
kubectl apply -f 02-core-app/manifests/extras/gateway-api.yaml
kubectl get gateway,httproute -n observability
kubectl describe gateway platform-gateway -n observability
```

3. Test HTTP→HTTPS redirect and header-based routing:

```bash
GW_IP=$(kubectl get gateway platform-gateway -n observability -o jsonpath='{.status.addresses[0].value}')
curl -ik --resolve shop.lab.local:80:$GW_IP http://shop.lab.local/
curl -k --resolve shop.lab.local:443:$GW_IP https://shop.lab.local/platform
curl -k -H "x-debug-route: checkout" --resolve shop.lab.local:443:$GW_IP https://shop.lab.local/healthz
```

### Option C: Istio Gateway, VirtualService & DestinationRule (`manifests/extras/istio-traffic.yaml`)

Demonstrates service-mesh L7 routing, retries, timeouts, and outlier detection
(circuit breaking):

```bash
# Requires Istio installed and sidecar injection enabled on namespace observability
kubectl label namespace observability istio-injection=enabled --overwrite
kubectl rollout restart deploy -n observability

kubectl apply -f 02-core-app/manifests/extras/istio-traffic.yaml
kubectl get gateway.networking.istio.io,virtualservice,destinationrule -n observability
```

## 2.3 Zero-trust pod networking (`manifests/extras/network-policy.yaml`)

Enforces a default-deny ingress policy in `observability`, allowing only the
expected call graph (`frontend → checkout → inventory/payment`) and metrics
scrapes from `monitoring` / `observability-manual`. Note: add an allow rule for
your Ingress/Gateway controller namespace before enabling in production.

```bash
kubectl apply -f 02-core-app/manifests/extras/network-policy.yaml
kubectl get networkpolicy -n observability
```

## 2.4 Storage & scheduled jobs (`claim-and-job.yaml`, `cronjob-backup.yaml`)

- **PVC & Job:** Verifies dynamic provisioning (`PVC` → `StorageClass` → `PV`)
  and Pod volume mounting (switch `storageClassName` to `longhorn-replicated` to
  test Longhorn from Step 01):

```bash
kubectl apply -f 02-core-app/manifests/extras/claim-and-job.yaml
kubectl wait -n observability --for=condition=complete job/storage-demo --timeout=180s
kubectl get pvc,pv -n observability
kubectl logs -n observability job/storage-demo
```

- **CronJob:** Schedules a hardened non-root synthetic check every 15 minutes:

```bash
kubectl apply -f 02-core-app/manifests/extras/cronjob-backup.yaml
kubectl create job --from=cronjob/frontend-synthetic-check manual-check-1 -n observability
kubectl logs -n observability job/manual-check-1
```

## 2.5 Scaling & high availability (`hpa.yaml`, `vpa.yaml`, `pdb.yaml`)

- **HPA** requires `metrics-server` and CPU requests on `frontend`:

```bash
kubectl apply -f 02-core-app/manifests/extras/hpa.yaml
kubectl get hpa -n observability
kubectl top pods -n observability
```

- **VPA** requires the VPA CRDs and recommender controller. `updateMode: "Off"`
  only computes recommendations without evicting Pods:

```bash
kubectl apply -f 02-core-app/manifests/extras/vpa.yaml
kubectl describe vpa checkout-recommendations -n observability
```

- **PodDisruptionBudget (`pdb.yaml`)** prevents voluntary node drains from taking
  all replicas down at once (scale `frontend` and `checkout` to `replicas >= 2`
  before draining a node):

```bash
kubectl apply -f 02-core-app/manifests/extras/pdb.yaml
kubectl get pdb -n observability
```

## 2.6 Security — RBAC (`manifests/extras/rbac.yaml`)

Practice least-privilege permissions and verify with `kubectl auth can-i`:

```bash
kubectl apply -f 02-core-app/manifests/extras/rbac.yaml
kubectl auth can-i list pods -n observability \
  --as=system:serviceaccount:observability:lab-reader
# Expected: yes

kubectl auth can-i get secrets -n observability \
  --as=system:serviceaccount:observability:lab-reader
# Expected: no
```

## Next step

Proceed to [Step 03 — Manual-First Observability Stack](../03-observability-manual/README.md).
