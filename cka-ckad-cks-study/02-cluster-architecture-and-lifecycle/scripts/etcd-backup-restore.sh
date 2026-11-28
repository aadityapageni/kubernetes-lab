#!/usr/bin/env bash
# CKA etcd backup & restore drill helper (safe by default — prints commands or runs backup).
#
# Usage:
#   ./etcd-backup-restore.sh --help
#   ./etcd-backup-restore.sh backup /tmp/etcd-backup.db
#   ./etcd-backup-restore.sh status /tmp/etcd-backup.db
#   ./etcd-backup-restore.sh restore-plan /tmp/etcd-backup.db /var/lib/etcd-from-backup
set -euo pipefail

CACERT="${ETCD_CACERT:-/etc/kubernetes/pki/etcd/ca.crt}"
CERT="${ETCD_CERT:-/etc/kubernetes/pki/etcd/server.crt}"
KEY="${ETCD_KEY:-/etc/kubernetes/pki/etcd/server.key}"
ENDPOINTS="${ETCD_ENDPOINTS:-https://127.0.0.1:2379}"

usage() {
  cat <<'EOF'
CKA etcd Backup & Restore Helper

Commands:
  backup <snapshot-file>
      Take a live etcd snapshot using ETCDCTL_API=3.
  status <snapshot-file>
      Verify snapshot integrity and print hash/revision/keys table.
  restore-plan <snapshot-file> <new-data-dir>
      Print the exact exam-safe restore commands without mutating a live control plane.

Environment overrides:
  ETCD_ENDPOINTS (default: https://127.0.0.1:2379)
  ETCD_CACERT    (default: /etc/kubernetes/pki/etcd/ca.crt)
  ETCD_CERT      (default: /etc/kubernetes/pki/etcd/server.crt)
  ETCD_KEY       (default: /etc/kubernetes/pki/etcd/server.key)
EOF
}

cmd="${1:-}"
case "$cmd" in
  backup)
    snapshot="${2:?Missing snapshot output path}"
    ETCDCTL_API=3 etcdctl \
      --endpoints="$ENDPOINTS" \
      --cacert="$CACERT" \
      --cert="$CERT" \
      --key="$KEY" \
      snapshot save "$snapshot"
    ETCDCTL_API=3 etcdutl snapshot status "$snapshot" --write-out=table 2>/dev/null \
      || ETCDCTL_API=3 etcdctl snapshot status "$snapshot" --write-out=table
    ;;
  status)
    snapshot="${2:?Missing snapshot path}"
    ETCDCTL_API=3 etcdutl snapshot status "$snapshot" --write-out=table 2>/dev/null \
      || ETCDCTL_API=3 etcdctl snapshot status "$snapshot" --write-out=table
    ;;
  restore-plan)
    snapshot="${2:?Missing snapshot path}"
    data_dir="${3:-/var/lib/etcd-from-backup}"
    cat <<EOF
# 1. Restore snapshot into a NEW data directory (never overwrite live /var/lib/etcd in place):
ETCDCTL_API=3 etcdutl snapshot restore "$snapshot" --data-dir="$data_dir"
# (On older etcdctl-only nodes: ETCDCTL_API=3 etcdctl snapshot restore "$snapshot" --data-dir="$data_dir")

# 2. Update /etc/kubernetes/manifests/etcd.yaml:
#    - spec.volumes[name=etcd-data].hostPath.path -> $data_dir
#    (Keep container mountPath and --data-dir inside the pod pointing to /var/lib/etcd)

# 3. Wait for kubelet to restart the static etcd pod, then verify:
kubectl get pods -n kube-system
kubectl get nodes
EOF
    ;;
  -h|--help|"")
    usage
    ;;
  *)
    echo "Unknown command: $cmd" >&2
    usage >&2
    exit 2
    ;;
esac
