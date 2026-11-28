#!/usr/bin/env bash
# Generate and create the ai-lab-secrets Secret imperatively so credentials are never committed.
#
# Usage:
#   ./create-secrets.sh
#   DISABLE_RAG_AUTH=true ./create-secrets.sh   # optional: leaves RAG_API_TOKEN empty
set -euo pipefail

namespace="${NAMESPACE:-ai-lab}"
secret_name="${SECRET_NAME:-ai-lab-secrets}"

if kubectl get secret "$secret_name" -n "$namespace" >/dev/null 2>&1; then
  echo "Secret '$secret_name' already exists in namespace '$namespace'." >&2
  echo "Delete it first if you intend to rotate credentials:" >&2
  echo "  kubectl delete secret $secret_name -n $namespace" >&2
  exit 1
fi

qdrant_api_key="$(openssl rand -hex 32)"
webui_secret_key="$(openssl rand -hex 32)"
if [[ "${DISABLE_RAG_AUTH:-false}" == "true" ]]; then
  rag_api_token=""
else
  rag_api_token="$(openssl rand -hex 32)"
fi

kubectl create secret generic "$secret_name" -n "$namespace" \
  --from-literal=QDRANT_API_KEY="$qdrant_api_key" \
  --from-literal=RAG_API_TOKEN="$rag_api_token" \
  --from-literal=WEBUI_SECRET_KEY="$webui_secret_key"

echo "Created secret '$secret_name' in namespace '$namespace'."
