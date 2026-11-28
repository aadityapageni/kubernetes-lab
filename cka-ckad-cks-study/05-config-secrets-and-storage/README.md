# Step 05 — Configuration, Secrets, Storage & `etcd` Encryption at Rest

**Applies to:** `CKA` (Storage 10% + Config) · `CKAD` (ConfigMaps/Secrets/Volumes 25%) · `CKS` (Secrets & `etcd` Encryption at Rest 20%)

Master every configuration and persistence primitive from Pod-level `ConfigMap`
and `Secret` consumption to dynamic `StorageClass` provisioning, volume
expansion, and encrypting Kubernetes Secrets at rest inside `etcd`.

---

## 5.1 ConfigMaps & Secrets (All 5 Consumption Patterns)

1. **Single key as env var:** `env[].valueFrom.configMapKeyRef` / `secretKeyRef` (optional: `optional: true`)
2. **All keys as env vars:** `envFrom[].configMapRef` / `secretRef`
3. **Mounted as a directory of files:** `volumes[].configMap` / `secret` (key name = filename; set `defaultMode: 0400` on Secrets!)
4. **Single file without wiping sibling directory entries:** use **`subPath`** on `volumeMounts[]` (caveat: `subPath` mounts do **NOT** auto-update when the ConfigMap/Secret changes!).
5. **Combined projected volume:** `volumes[].projected.sources` combines ConfigMaps, Secrets, `downwardAPI` (Pod name/namespace/IP), and `serviceAccountToken` (time-bound JWT with `audience` & `expirationSeconds`) into one directory.

> **Exam security rule (CKS):** Prefer mounting Secrets as read-only files
> (`readOnly: true`, `defaultMode: 0400`) over environment variables (env vars
> can leak into crash dumps, `kubectl describe`, or `/proc/<pid>/environ`).
> Remember: base64 is **encoding, NOT encryption**!

---

## 5.2 Volumes, PV, PVC, StorageClasses & Volume Expansion

| Volume Type | Scope / Lifetime | Typical Exam Use |
|---|---|---|
| `emptyDir` | Ephemeral (Pod lifetime; `medium: Memory` = tmpfs) | Shared scratch space between initContainer / sidecar / app |
| `hostPath` | Node filesystem (`Directory`, `File`, `DirectoryOrCreate`) | Control-plane static pods (`etcd`, audit logs) — **forbidden under `restricted` PSA!** |
| `PersistentVolume` / `PersistentVolumeClaim` | Independent of Pod lifecycle | Databases, stateful workloads |

### Binding & Lifecycle Rules (CKA favorite!)
- **Static provisioning:** Admin creates `PV`, user creates `PVC` with matching `storageClassName`, compatible `accessModes` (`RWO`, `ROX`, `RWX`, `RWOP`), and `PV.capacity >= PVC.request`.
- **Dynamic provisioning:** `PVC` references a `StorageClass` (`provisioner: ...`) → CSI driver dynamically creates the `PV`.
- **`volumeBindingMode`:**
  - `Immediate`: binds as soon as PVC is created (can bind in the wrong zone/node!).
  - `WaitForFirstConsumer`: waits until a Pod using the PVC is scheduled (preferred for local storage & multi-AZ clusters!).
- **`reclaimPolicy`:**
  - `Delete`: deleting PVC deletes the PV and backing volume.
  - `Retain`: deleting PVC leaves PV in `Released` state (data preserved; clear `pv.spec.claimRef` to rebind).
- **Online Volume Expansion:** Requires `allowVolumeExpansion: true` on the `StorageClass`. Edit or patch the PVC:
  ```bash
  kubectl patch pvc app-data -n exam-storage -p '{"spec":{"resources":{"requests":{"storage":"2Gi"}}}}'
  ```

---

## 5.3 Encrypting Secrets at Rest in `etcd` (Guaranteed CKS Skill!)

By default, Kubernetes stores `Secret` objects in `etcd` as **unencrypted
base64 plaintext**! Anyone with read access to `etcd` or an etcd snapshot can
read every Secret unless `EncryptionConfiguration` is enabled on
`kube-apiserver`.

### Exact 4-step exam procedure

1. **Generate a 32-byte base64 encryption key:**
   ```bash
   head -c 32 /dev/urandom | base64
   ```
2. **Create `/etc/kubernetes/enc/enc.yaml`** (see [`manifests/etcd-encryption-config.yaml`](manifests/etcd-encryption-config.yaml) for the complete template):
   - The **FIRST** provider in `providers:` is used to **encrypt all new writes**.
   - Subsequent providers (including `identity: {}`) are used in order to **decrypt existing records**.
   - Supported providers: `aescbc` (most common on CKS), `aesgcm`, `secretbox`, `kms` (v2), `identity` (plaintext).
3. **Update `/etc/kubernetes/manifests/kube-apiserver.yaml`:**
   - Add flag: `--encryption-provider-config=/etc/kubernetes/enc/enc.yaml`
   - Mount `/etc/kubernetes/enc` (`readOnly: true`) via `volumeMounts` + `volumes` (`hostPath`).
   - Wait for `kube-apiserver` static pod to restart (`sudo crictl ps | grep kube-apiserver`).
4. **Re-encrypt ALL existing Secrets & verify in `etcd`:**
   ```bash
   # Force every existing Secret to be rewritten with the new encryption provider
   kubectl get secrets --all-namespaces -o json | kubectl replace -f -

   # Verify ciphertext prefix (`k8s:enc:aescbc:v1:key1:`) directly in etcd
   ETCDCTL_API=3 sudo etcdctl \
     --endpoints=https://127.0.0.1:2379 \
     --cacert=/etc/kubernetes/pki/etcd/ca.crt \
     --cert=/etc/kubernetes/pki/etcd/server.crt \
     --key=/etc/kubernetes/pki/etcd/server.key \
     get /registry/secrets/exam-storage/app-credentials | hexdump -C
   ```

> **Decrypting / rotating keys:** To rotate, put `key2` FIRST above `key1`,
> restart apiserver, re-encrypt all secrets, then remove `key1`. To disable
> encryption, put `identity: {}` FIRST, restart, rewrite all secrets, then
> remove the flag.

---

## Step 05 Practice Drill

Manifests: [`manifests/config-and-storage.yaml`](manifests/config-and-storage.yaml) and [`manifests/etcd-encryption-config.yaml`](manifests/etcd-encryption-config.yaml).

```bash
kubectl apply -f cka-ckad-cks-study/05-config-secrets-and-storage/manifests/config-and-storage.yaml
kubectl apply -f cka-ckad-cks-study/05-config-secrets-and-storage/manifests/etcd-encryption-config.yaml

kubectl get cm,secret,pvc,pod -n exam-storage
kubectl exec -n exam-storage config-storage-demo -- ls -la /etc/projected /data

# Cleanup
kubectl delete namespace exam-storage --ignore-not-found
```

---

**Next step:** [Step 06 — Networking, Services, Ingress, Gateway API, NetworkPolicies & Pod-to-Pod mTLS](../06-networking-gateway-and-mesh-tls/README.md)
