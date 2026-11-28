#!/usr/bin/env bash
# Upload and restore a Qdrant snapshot into a collection.
#
# Usage:
#   ./restore-qdrant.sh <snapshot-file> [collection]
# Example:
#   ./restore-qdrant.sh documents.snapshot documents
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <snapshot-file> [collection]" >&2
  exit 2
fi

snapshot_file="$1"
collection="${2:-documents}"
namespace="${NAMESPACE:-ai-lab}"
local_port="${LOCAL_PORT:-16333}"

if [[ ! -f "$snapshot_file" ]]; then
  echo "Snapshot file not found: $snapshot_file" >&2
  exit 1
fi

qkey="$(kubectl get secret ai-lab-secrets -n "$namespace" -o jsonpath='{.data.QDRANT_API_KEY}' | base64 -d)"

kubectl port-forward -n "$namespace" svc/qdrant "${local_port}:6333" >/dev/null 2>&1 &
pf_pid=$!
trap 'kill "$pf_pid" 2>/dev/null || true' EXIT

for _ in $(seq 1 20); do
  if curl -fsS "http://127.0.0.1:${local_port}/readyz" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

curl -fsS -X POST -H "api-key: $qkey" \
  "http://127.0.0.1:${local_port}/collections/${collection}/snapshots/upload?priority=snapshot" \
  -F "snapshot=@${snapshot_file}"
echo
echo "Restored '$snapshot_file' into collection '$collection'."
