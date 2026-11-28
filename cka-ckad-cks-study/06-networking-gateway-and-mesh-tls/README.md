# Step 06 — Networking, Services, Ingress, Gateway API, NetworkPolicies & Pod-to-Pod mTLS

**Applies to:** `CKA` (Services & Networking 20%) · `CKAD` (Services & Networking 20%) · `CKS` (Cluster Setup 15% + Minimize Microservice Vulnerabilities 20%)

Master every Kubernetes networking layer from ClusterIP & CoreDNS through
Ingress + TLS, modern **Gateway API**, zero-trust **NetworkPolicies** (including
node metadata blocking), and **Pod-to-Pod encryption** with Cilium & Istio mTLS.

---

## 6.1 Services, Endpoints, EndpointSlices & CoreDNS

| Service Type | Behavior | Exam Gotcha |
|---|---|---|
| `ClusterIP` *(default)* | Virtual IP reachable inside the cluster only | Check `kubectl get endpoints <svc>` — empty means selector mismatch or failing `readinessProbe`! |
| `NodePort` | Exposes `<NodeIP>:30000-32767` on every node + ClusterIP | `port` = Service port, `targetPort` = container port, `nodePort` = host port |
| `LoadBalancer` | Allocates external IP via cloud LB or Cilium IPPool/MetalLB + NodePort + ClusterIP | On bare-metal requires an IP pool + L2/BGP announcement |
| Headless (`clusterIP: None`) | No virtual IP; DNS returns individual Pod IPs directly | Required for `StatefulSet` stable DNS (`pod-0.svc.ns.svc.cluster.local`) |
| `ExternalName` | Returns a DNS CNAME record to an external hostname | No selector, no Endpoints, no ClusterIP |

### CoreDNS records (memorize!)
- **Service:** `<service>.<namespace>.svc.cluster.local`
- **Pod:** `<pod-ip-dashed>.<namespace>.pod.cluster.local` (e.g. `10-244-1-5.default.pod.cluster.local`)
- **Verify CoreDNS:**
  ```bash
  kubectl -n kube-system get pods -l k8s-app=kube-dns
  kubectl -n kube-system get cm coredns -o yaml
  kubectl run dns --rm -it --restart=Never --image=busybox:1.36.1 -- nslookup kubernetes.default.svc.cluster.local
  ```

---

## 6.2 Classic `Ingress` + TLS + NGINX Annotations (CKA, CKAD & CKS)

```bash
# 1. Create a TLS Secret (CKS/CKA favorite!)
kubectl create secret tls exam-tls --cert=tls.crt --key=tls.key -n exam-net

# 2. Generate Ingress YAML imperatively with TLS
kubectl create ingress web-ing -n exam-net \
  --class=nginx \
  --rule="web.exam.local/=web-svc:80,tls=exam-tls" \
  --dry-run=client -o yaml > ingress.yaml
```

Key NGINX Ingress security annotations (allowed docs on CKS: `kubernetes.github.io/ingress-nginx/user-guide/nginx-configuration/`):
- `nginx.ingress.kubernetes.io/ssl-redirect: "true"`
- `nginx.ingress.kubernetes.io/force-ssl-redirect: "true"`
- `nginx.ingress.kubernetes.io/rewrite-target: /$2`

---

## 6.3 Kubernetes Gateway API (CKA 2025/2026 Core Competency!)

Allowed docs on CKA: `https://gateway-api.sigs.k8s.io/`

Gateway API separates responsibilities into role-oriented resources:
1. **`GatewayClass`** (cluster-scoped, infrastructure provider: `cilium`, `nginx`, `envoy-gateway`, `istio`)
2. **`Gateway`** (platform team: defines ports 80/443, hostnames, TLS `certificateRefs`, `allowedRoutes`)
3. **`HTTPRoute`** (app team: attaches via `parentRefs` to a `Gateway`, defines `matches` by path/header/query, `filters` like `RequestRedirect` / `URLRewrite`, and weighted `backendRefs` for canary splits!)
4. **`ReferenceGrant`** (required when an `HTTPRoute` in namespace A routes to a `Service` in namespace B, or a `Gateway` references a TLS `Secret` in another namespace!)

See [`manifests/01-services-ingress-gateway.yaml`](manifests/01-services-ingress-gateway.yaml).

---

## 6.4 `NetworkPolicy` — Zero-Trust Rules, AND vs OR & Metadata Protection

> **The #1 NetworkPolicy exam trap (AND vs OR):**
> ```yaml
> # AND (BOTH namespaceSelector AND podSelector must match — single `-` item):
> - from:
>     - namespaceSelector:
>         matchLabels: { env: prod }
>       podSelector:
>         matchLabels: { role: frontend }
>
> # OR (EITHER namespaceSelector OR podSelector matches — TWO `-` items):
> - from:
>     - namespaceSelector:
>         matchLabels: { env: prod }
>     - podSelector:
>         matchLabels: { role: frontend }
> ```

### Essential CKS NetworkPolicy patterns
1. **Default-deny ALL Ingress & Egress** (`podSelector: {}`, `policyTypes: [Ingress, Egress]`).
2. **Allow CoreDNS Egress** (UDP/TCP 53 to `kube-system` / `k8s-app: kube-dns`) — forgetting DNS egress breaks every app!
3. **Protect Node / Cloud Metadata Endpoints (CKS official bullet!):** Allow outbound internet `0.0.0.0/0` **except** `169.254.169.254/32` via `ipBlock.except`.

---

## 6.5 Pod-to-Pod Encryption — Cilium & Istio mTLS (CKS Core Competency!)

Allowed docs on CKS: `https://docs.cilium.io/en/stable` and `https://istio.io/latest/docs/`.

### Option A: Istio STRICT mTLS (`PeerAuthentication`)
1. Enable sidecar injection on the namespace:
   ```bash
   kubectl label namespace exam-cka istio-injection=enabled --overwrite
   kubectl rollout restart deployment -n exam-cka
   ```
2. Enforce `STRICT` mutual TLS (rejects all plaintext pod-to-pod traffic inside the namespace, or mesh-wide when placed in `istio-system`): see `PeerAuthentication/default` in [`manifests/02-network-policies-and-mtls.yaml`](manifests/02-network-policies-and-mtls.yaml).

### Option B: Cilium Transparent Encryption (WireGuard / IPsec) & `CiliumNetworkPolicy`
- Check Cilium encryption status: `cilium status` or inspect `kube-system` ConfigMap `cilium-config` (`enable-wireguard: "true"`, `encrypt-node: "true"`).
- `CiliumNetworkPolicy` supports L3/L4 + L7 HTTP method/path rules AND DNS-based egress (`toFQDNs`).

---

## Step 06 Practice Drill

```bash
kubectl apply -f cka-ckad-cks-study/06-networking-gateway-and-mesh-tls/manifests/01-services-ingress-gateway.yaml
kubectl apply -f cka-ckad-cks-study/06-networking-gateway-and-mesh-tls/manifests/02-network-policies-and-mtls.yaml
kubectl get svc,ingress,netpol -n exam-cka

# Cleanup
kubectl delete namespace exam-cka --ignore-not-found
```

---

**Next step:** [Step 07 — Packaging & Extensibility: Helm, Kustomize, CRDs, Operators & CEL Admission](../07-packaging-and-extensibility/README.md)
