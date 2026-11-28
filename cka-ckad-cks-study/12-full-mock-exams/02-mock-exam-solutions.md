# Full Unified Mock Exam — Verified Solutions & Scoring Guide

Grade each task strictly: award full points only when both the configuration AND
live verification match the requirements.

---

### Solution 1 — JSONPath Node Report *(3 pts)*
```bash
kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.addresses[?(@.type=="InternalIP")].address}{"\t"}{.status.nodeInfo.kubeletVersion}{"\n"}{end}' > /tmp/nodes-report.txt
cat /tmp/nodes-report.txt
```

### Solution 2 — `etcd` Snapshot Backup & Restore *(7 pts)*
```bash
# Inspect exact flags
sudo grep -E "listen-client-urls|trusted-ca-file|cert-file|key-file" /etc/kubernetes/manifests/etcd.yaml

# Take snapshot & verify
ETCDCTL_API=3 sudo etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /tmp/exam-etcd.db
ETCDCTL_API=3 sudo etcdutl snapshot status /tmp/exam-etcd.db --write-out=table

# Restore into NEW host directory
ETCDCTL_API=3 sudo etcdutl snapshot restore /tmp/exam-etcd.db --data-dir=/var/lib/etcd-exam-restore
# In /etc/kubernetes/manifests/etcd.yaml change ONLY:
#   spec.volumes[name=etcd-data].hostPath.path -> /var/lib/etcd-exam-restore
```

### Solution 3 — `kubeadm` Upgrade Order *(6 pts)*
1. Control-plane node: `kubectl drain <cp> --ignore-daemonsets --delete-emptydir-data` → switch apt repo to `v1.37` → unhold/install/hold `kubeadm='1.37.*'` → `sudo kubeadm upgrade plan` → `sudo kubeadm upgrade apply v1.37.x` → unhold/install/hold `kubelet='1.37.*' kubectl='1.37.*'` → `sudo systemctl daemon-reload && sudo systemctl restart kubelet` → `kubectl uncordon <cp>`.
2. Each worker node: `kubectl drain <w> --ignore-daemonsets --delete-emptydir-data` → switch apt repo → upgrade `kubeadm` → `sudo kubeadm upgrade node` → upgrade `kubelet` & `kubectl` → restart `kubelet` → `kubectl uncordon <w>`.
3. Verify: `kubectl get nodes` (all `Ready` at `v1.37.x`).

### Solution 4 — Multi-Container Pod with Native Sidecar & Probes *(6 pts)*
```bash
kubectl create namespace mock-dev
cat <<'EOF' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: log-app
  namespace: mock-dev
spec:
  replicas: 2
  selector:
    matchLabels:
      app: log-app
  template:
    metadata:
      labels:
        app: log-app
    spec:
      initContainers:
        - name: seed
          image: busybox:1.36.1
          command: ["sh", "-c", "echo ready > /work/app.log"]
          volumeMounts:
            - name: logs
              mountPath: /work
        - name: shipper
          image: busybox:1.36.1
          restartPolicy: Always
          command: ["sh", "-c", "tail -n+1 -F /var/log/app/app.log"]
          volumeMounts:
            - name: logs
              mountPath: /var/log/app
              readOnly: true
      containers:
        - name: web
          image: nginx:1.27-alpine
          ports:
            - containerPort: 80
          readinessProbe:
            httpGet:
              path: /
              port: 80
            periodSeconds: 5
          livenessProbe:
            httpGet:
              path: /
              port: 80
            initialDelaySeconds: 10
          volumeMounts:
            - name: logs
              mountPath: /var/log/app
      volumes:
        - name: logs
          emptyDir: {}
EOF
kubectl logs -n mock-dev deploy/log-app -c shipper
```

### Solution 5 — Native Canary Deployment (25%) *(5 pts)*
```bash
kubectl create deploy shop-v1 --image=nginx:1.27-alpine --replicas=3 -n mock-dev
kubectl label deploy shop-v1 app=shop version=v1 -n mock-dev
kubectl patch deploy shop-v1 -n mock-dev -p '{"spec":{"template":{"metadata":{"labels":{"app":"shop","version":"v1"}}}}}'

kubectl create deploy shop-v2 --image=nginx:1.27-alpine --replicas=1 -n mock-dev
kubectl label deploy shop-v2 app=shop version=v2 -n mock-dev
kubectl patch deploy shop-v2 -n mock-dev -p '{"spec":{"template":{"metadata":{"labels":{"app":"shop","version":"v2"}}}}}'

kubectl create svc clusterip shop-svc --tcp=80:80 -n mock-dev --dry-run=client -o yaml \
  | sed 's/app: shop-svc/app: shop/' | kubectl apply -f -
kubectl get endpoints shop-svc -n mock-dev   # must show 4 pod IPs!
```

### Solution 6 — Parallel `Job` & `CronJob` *(4 pts)*
```bash
cat <<'EOF' | kubectl apply -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: batch-run
  namespace: mock-dev
spec:
  completions: 4
  parallelism: 2
  backoffLimit: 1
  activeDeadlineSeconds: 45
  template:
    spec:
      restartPolicy: Never
      containers:
        - name: worker
          image: busybox:1.36.1
          command: ["sh", "-c", "echo ok; sleep 1"]
---
apiVersion: batch/v1
kind: CronJob
metadata:
  name: ping-cron
  namespace: mock-dev
spec:
  schedule: "*/5 * * * *"
  concurrencyPolicy: Forbid
  successfulJobsHistoryLimit: 2
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: Never
          containers:
            - name: ping
              image: busybox:1.36.1
              command: ["date", "-u"]
EOF
kubectl create job --from=cronjob/ping-cron ping-manual-1 -n mock-dev
kubectl logs -n mock-dev job/ping-manual-1
```

### Solution 7 — Dedicated Node (Taint + Toleration + Required `nodeAffinity`) *(5 pts)*
```bash
NODE=$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].metadata.name}')
kubectl label node "$NODE" tier=payments
kubectl taint node "$NODE" tier=payments:NoSchedule
kubectl create namespace mock-sched
cat <<'EOF' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: payments-api
  namespace: mock-sched
spec:
  replicas: 1
  selector:
    matchLabels:
      app: payments-api
  template:
    metadata:
      labels:
        app: payments-api
    spec:
      tolerations:
        - key: tier
          operator: Equal
          value: payments
          effect: NoSchedule
      affinity:
        nodeAffinity:
          requiredDuringSchedulingIgnoredDuringExecution:
            nodeSelectorTerms:
              - matchExpressions:
                  - key: tier
                    operator: In
                    values: ["payments"]
      containers:
        - name: api
          image: nginx:1.27-alpine
          resources:
            requests:
              cpu: 50m
              memory: 64Mi
            limits:
              cpu: 200m
              memory: 128Mi
EOF
kubectl get pods -n mock-sched -o wide
# Cleanup taint & label:
kubectl taint node "$NODE" tier=payments:NoSchedule-
kubectl label node "$NODE" tier-
```

### Solution 8 — `LimitRange`, `ResourceQuota`, `HPA` v2 & `PDB` *(5 pts)*
```bash
cat <<'EOF' | kubectl apply -f -
apiVersion: v1
kind: LimitRange
metadata:
  name: sched-limits
  namespace: mock-sched
spec:
  limits:
    - type: Container
      defaultRequest: { cpu: 50m, memory: 64Mi }
      default: { cpu: 200m, memory: 128Mi }
---
apiVersion: v1
kind: ResourceQuota
metadata:
  name: sched-quota
  namespace: mock-sched
spec:
  hard:
    requests.cpu: "2"
    limits.memory: 2Gi
    pods: "10"
---
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: payments-hpa
  namespace: mock-sched
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: payments-api
  minReplicas: 2
  maxReplicas: 6
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
---
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: payments-pdb
  namespace: mock-sched
spec:
  minAvailable: 1
  selector:
    matchLabels:
      app: payments-api
EOF
kubectl get limitrange,quota,hpa,pdb -n mock-sched
```

### Solution 9 — Projected ConfigMap/Secret & PVC *(5 pts)*
Reference manifest: [`../05-config-secrets-and-storage/manifests/config-and-storage.yaml`](../05-config-secrets-and-storage/manifests/config-and-storage.yaml) (adapt namespace to `mock-store`, `cfg`, `cred`, `data-pvc`, `store-pod`). Verify with:
```bash
kubectl exec -n mock-store store-pod -- sh -c 'echo $MODE && ls -la /etc/app /data'
```

### Solution 10 — Gateway API (`Gateway` + HTTP→HTTPS Redirect + 80/20 Split) *(6 pts)*
```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: mock-gw
  namespace: mock-net
spec:
  gatewayClassName: cilium
  listeners:
    - name: http
      protocol: HTTP
      port: 80
      hostname: app.mock.local
      allowedRoutes: { namespaces: { from: Same } }
    - name: https
      protocol: HTTPS
      port: 443
      hostname: app.mock.local
      tls:
        mode: Terminate
        certificateRefs: [{ kind: Secret, name: mock-tls }]
      allowedRoutes: { namespaces: { from: Same } }
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: mock-redirect
  namespace: mock-net
spec:
  parentRefs: [{ name: mock-gw, sectionName: http }]
  hostnames: ["app.mock.local"]
  rules:
    - filters:
        - type: RequestRedirect
          requestRedirect: { scheme: https, statusCode: 301 }
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: mock-canary
  namespace: mock-net
spec:
  parentRefs: [{ name: mock-gw, sectionName: https }]
  hostnames: ["app.mock.local"]
  rules:
    - matches: [{ path: { type: PathPrefix, value: / } }]
      backendRefs:
        - { name: svc-v1, port: 80, weight: 80 }
        - { name: svc-v2, port: 80, weight: 20 }
```

### Solution 11 — Zero-Trust `NetworkPolicy` (Default-Deny + AND + Metadata Block) *(6 pts)*
Exact template in [`../06-networking-gateway-and-mesh-tls/manifests/02-network-policies-and-mtls.yaml`](../06-networking-gateway-and-mesh-tls/manifests/02-network-policies-and-mtls.yaml):
- `default-deny-all` (`podSelector: {}`, `policyTypes: [Ingress, Egress]`)
- `allow-api-to-db`: single `- from:` item containing BOTH `namespaceSelector: { matchLabels: { env: prod } }` AND `podSelector: { matchLabels: { role: api } }`
- `allow-dns-and-block-metadata`: CoreDNS TCP/UDP `53` + `ipBlock: { cidr: 0.0.0.0/0, except: [169.254.169.254/32] }` on TCP `443`.

### Solution 12 — Istio `STRICT` mTLS *(4 pts)*
```bash
kubectl label namespace mock-net istio-injection=enabled --overwrite
cat <<'EOF' | kubectl apply -f -
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata:
  name: default
  namespace: mock-net
spec:
  mtls:
    mode: STRICT
EOF
```

### Solution 13 — Helm v3 & Kustomize *(5 pts)*
```bash
# Kustomize
kubectl kustomize cka-ckad-cks-study/07-packaging-and-extensibility/manifests

# Helm v3 lifecycle
helm show values <repo>/<chart>
helm upgrade --install my-rel <repo>/<chart> -n mock-helm --create-namespace --set replicaCount=2
helm history my-rel -n mock-helm
helm rollback my-rel 1 -n mock-helm
```

### Solution 14 — SA Hardening, RBAC & CSR *(6 pts)*
```bash
kubectl create namespace mock-sec
kubectl patch sa default -n mock-sec -p '{"automountServiceAccountToken": false}'
kubectl create sa ci-reader -n mock-sec
kubectl patch sa ci-reader -n mock-sec -p '{"automountServiceAccountToken": false}'
cat <<'EOF' | kubectl apply -f -
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: ci-reader-role
  namespace: mock-sec
rules:
  - apiGroups: [""]
    resources: ["pods"]
    verbs: ["get", "list"]
  - apiGroups: [""]
    resources: ["configmaps"]
    resourceNames: ["public-cfg"]
    verbs: ["get"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ci-reader-rb
  namespace: mock-sec
subjects:
  - kind: ServiceAccount
    name: ci-reader
    namespace: mock-sec
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: Role
  name: ci-reader-role
EOF
kubectl auth can-i list pods -n mock-sec --as=system:serviceaccount:mock-sec:ci-reader    # yes
kubectl auth can-i get secrets -n mock-sec --as=system:serviceaccount:mock-sec:ci-reader  # no

# CSR for user dev1 (group qa)
openssl genrsa -out /tmp/dev1.key 2048
openssl req -new -key /tmp/dev1.key -out /tmp/dev1.csr -subj "/CN=dev1/O=qa"
CSR_B64=$(base64 -w0 /tmp/dev1.csr)
cat <<EOF | kubectl apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: dev1-csr
spec:
  request: ${CSR_B64}
  signerName: kubernetes.io/kube-apiserver-client
  usages: ["client auth"]
EOF
kubectl certificate approve dev1-csr
```

### Solution 15 — PSA `restricted` & `RuntimeClass` *(5 pts)*
```bash
kubectl label ns mock-sec \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/warn=restricted --overwrite
cat <<'EOF' | kubectl apply -f -
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: gvisor
handler: runsc
---
apiVersion: v1
kind: Pod
metadata:
  name: sec-pod
  namespace: mock-sec
spec:
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 10001
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: app
      image: busybox:1.36.1
      command: ["sh", "-c", "sleep 3600"]
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: ["ALL"]
      volumeMounts:
        - name: tmp
          mountPath: /tmp
  volumes:
    - name: tmp
      emptyDir: {}
EOF
```

### Solution 16 — CIS Hardening, AppArmor & Seccomp *(5 pts)*
1. **`/etc/kubernetes/manifests/kube-apiserver.yaml`:** `--anonymous-auth=false`, `--authorization-mode=Node,RBAC`, `--profiling=false`.
   **`/var/lib/kubelet/config.yaml`:** `authentication.anonymous.enabled: false`, `authorization.mode: Webhook`, `readOnlyPort: 0`, then `sudo systemctl restart kubelet`.
2. Worker node: `sudo apparmor_parser -q /etc/apparmor.d/deny-write && sudo aa-status | grep deny-write`.
   Pod/container `securityContext`:
   ```yaml
   securityContext:
     appArmorProfile:
       type: Localhost
       localhostProfile: deny-write
     seccompProfile:
       type: Localhost
       localhostProfile: profiles/audit.json
   ```

### Solution 17 — `etcd` Encryption at Rest *(5 pts)*
1. Key: `head -c 32 /dev/urandom | base64`.
2. Write `/etc/kubernetes/enc/enc.yaml` (`aescbc` first, `identity: {}` second — see [`../05-config-secrets-and-storage/manifests/etcd-encryption-config.yaml`](../05-config-secrets-and-storage/manifests/etcd-encryption-config.yaml)).
3. Add `--encryption-provider-config=/etc/kubernetes/enc/enc.yaml` + `hostPath` mount of `/etc/kubernetes/enc` (`readOnly: true`) in `/etc/kubernetes/manifests/kube-apiserver.yaml`.
4. Re-encrypt all existing secrets: `kubectl get secrets -A -o json | kubectl replace -f -`.
5. Verify in etcd: `ETCDCTL_API=3 sudo etcdctl ... get /registry/secrets/<ns>/<name> | hexdump -C` → starts with `k8s:enc:aescbc:v1:key1:`.

### Solution 18 — Supply Chain (`bom`, `trivy`, `ImagePolicyWebhook`) *(5 pts)*
```bash
bom generate --image nginx:1.27-alpine --output /tmp/nginx.spdx
trivy image --severity HIGH,CRITICAL nginx:1.27-alpine
```
For `ImagePolicyWebhook`: see [`../09-workload-isolation-and-supply-chain/manifests/02-image-policy-webhook-config.yaml`](../09-workload-isolation-and-supply-chain/manifests/02-image-policy-webhook-config.yaml) (`defaultAllow: false`), add `ImagePolicyWebhook` to `--enable-admission-plugins`, add `--admission-control-config-file=/etc/kubernetes/admission/admission-config.yaml`, and mount `/etc/kubernetes/admission` (`readOnly: true`) into `kube-apiserver.yaml`.

### Solution 19 — Audit Policy & Falco Rule *(4 pts)*
- Audit policy: [`../10-observability-audit-and-runtime-sec/manifests/01-audit-policy.yaml`](../10-observability-audit-and-runtime-sec/manifests/01-audit-policy.yaml) (add `--audit-policy-file`, `--audit-log-path`, `--audit-log-maxage/maxbackup/maxsize`, and BOTH `/etc/kubernetes/audit` + `/var/log/kubernetes/audit` mounts in `kube-apiserver.yaml`).
- Falco rule: [`../10-observability-audit-and-runtime-sec/manifests/02-falco-custom-rules.yaml`](../10-observability-audit-and-runtime-sec/manifests/02-falco-custom-rules.yaml) placed in `/etc/falco/falco_rules.local.yaml`, then `sudo systemctl restart falco`.

### Solution 20 — Networking Troubleshooting *(3 pts)*
```bash
# 1. Check Endpoints (empty -> selector mismatch or readinessProbe failure)
kubectl get endpoints broken-svc -n mock-dev
# 2. Compare Service selector + targetPort vs Pod labels + containerPort
kubectl describe svc broken-svc -n mock-dev
kubectl get pods -n mock-dev --show-labels -o wide
# 3. Inspect NetworkPolicies in namespace
kubectl get netpol -n mock-dev -o yaml
# 4. Test connectivity directly from a throwaway pod
kubectl run netdbg --rm -it --restart=Never --image=busybox:1.36.1 -n mock-dev -- wget -qO- --timeout=5 http://broken-svc
```

---

### Cleanup after mock exam
```bash
kubectl delete namespace mock-dev mock-sched mock-store mock-net mock-sec mock-helm --ignore-not-found
kubectl delete csr dev1-csr --ignore-not-found
kubectl delete runtimeclass gvisor --ignore-not-found
```
