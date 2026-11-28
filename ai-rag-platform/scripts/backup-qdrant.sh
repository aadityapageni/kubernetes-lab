#!/usr/bin/env bash
# Create a Qdrant snapshot for a collection and download it locally.
#
# Usage:
#   ./backup-qdrant.sh [output-file] [collection]
# Example:
#   ./backup-qdrant.sh documents.snapshot documents
set -euo pipefail

output_file="${1:-documents.snapshot}"
collection="${2:-documents}"
namespace="${NAMESPACE:-ai-lab}"
local_port="${LOCAL_PORT:-16333}"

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

snapshot_name="$(
  curl -fsS -X POST -H "api-key: $qkey" \
    "http://127.0.0.1:${local_port}/collections/${collection}/snapshots" \
    | python3 -c 'import json, sys; print(json.load(sys.stdin)["result"]["name"])'
)"

echo "Downloading snapshot '$snapshot_name' to '$output_file'..."
curl -fsS -H "api-key: $qkey" -o "$output_file" \
  "http://127.0.0.1:${local_port}/collections/${collection}/snapshots/${snapshot_name}"

echo "Saved snapshot to $output_file"
