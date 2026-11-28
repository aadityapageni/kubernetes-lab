#!/usr/bin/env bash
# Run the one-shot in-cluster Ollama connectivity Job and display its logs.
#
# Usage:
#   ./check-ollama.sh
set -euo pipefail

lab_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
namespace="${NAMESPACE:-ai-lab}"
timeout="${TIMEOUT:-180s}"

kubectl delete job ollama-check -n "$namespace" --ignore-not-found
kubectl apply -f "$lab_dir/manifests/02-connectivity/ollama-check.yaml"

status=0
kubectl wait --for=condition=complete job/ollama-check -n "$namespace" --timeout="$timeout" || status=$?
kubectl logs job/ollama-check -n "$namespace"
exit "$status"
