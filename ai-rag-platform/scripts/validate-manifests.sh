#!/usr/bin/env bash
# Render all Kustomize stages in this lab and optionally validate schemas with kubeconform.
#
# Usage:
#   ./validate-manifests.sh
set -euo pipefail

lab_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
manifests_dir="$lab_dir/manifests"

for stage in 01-base 03-qdrant 04-rag-api 05-open-webui; do
  echo "==> Rendering manifests/$stage"
  kubectl kustomize "$manifests_dir/$stage" >/dev/null
  echo "ok"
done

if command -v kubeconform >/dev/null 2>&1; then
  echo "==> Validating rendered manifests with kubeconform"
  {
    kubectl kustomize "$manifests_dir/01-base"
    echo "---"
    cat "$manifests_dir/02-connectivity/ollama-check.yaml"
    echo "---"
    kubectl kustomize "$manifests_dir/03-qdrant"
    echo "---"
    kubectl kustomize "$manifests_dir/04-rag-api"
    echo "---"
    kubectl kustomize "$manifests_dir/05-open-webui"
  } | kubeconform -strict -summary -ignore-missing-schemas
else
  echo "kubeconform not found; skipped schema validation (kustomize render succeeded)."
fi
