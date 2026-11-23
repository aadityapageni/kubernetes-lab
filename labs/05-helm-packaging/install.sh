#!/usr/bin/env bash
# Install the observability stack for the otel-shop lab.
#
# Usage:
#   ./install.sh                  # install monitoring stack, then the app
#   ./install.sh --monitoring-only
#   ./install.sh --app-only
#
# Prerequisites: kubectl, helm, cluster access.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
chart_dir="$repo_root/charts/otel-shop"
values_file="$repo_root/labs/05-helm-packaging/kube-prometheus-stack-values.yaml"
monitoring_version="${MONITORING_VERSION:-92.17.1}"

install_monitoring=false
install_app=false

if [[ $# -eq 0 ]]; then
  install_monitoring=true
  install_app=true
else
  for arg in "$@"; do
    case "$arg" in
      --monitoring-only) install_monitoring=true ;;
      --app-only) install_app=true ;;
      -h|--help)
        sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
      *)
        echo "Unknown argument: $arg" >&2
        exit 2
        ;;
    esac
  done
fi

if [[ "$install_monitoring" == true ]]; then
  echo "==> Installing kube-prometheus-stack ${monitoring_version} in namespace monitoring"
  helm upgrade --install monitoring \
    oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
    -n monitoring --create-namespace \
    --version "$monitoring_version" \
    -f "$values_file"

  echo "==> Waiting for Prometheus Operator CRDs"
  kubectl wait --for condition=established \
    crd/servicemonitors.monitoring.coreos.com \
    crd/prometheusrules.monitoring.coreos.com \
    --timeout=120s
fi

if [[ "$install_app" == true ]]; then
  echo "==> Installing otel-shop chart in namespace otel-shop"
  helm upgrade --install otel-shop "$chart_dir" \
    -n otel-shop --create-namespace

  echo "==> Waiting for app deployments"
  for deployment in frontend checkout inventory payment otel-shop-otel-collector jaeger; do
    kubectl rollout status "deployment/$deployment" -n otel-shop --timeout=180s || true
  done

  echo
  echo "If app Pods are ErrImagePull with x509 errors, trust the Harbor CA:"
  echo "  see labs/00-cluster-foundation/README.md or docs/OBSERVABILITY.md"
fi

echo
echo "==> Current state"
helm list -n monitoring 2>/dev/null || true
helm list -n otel-shop 2>/dev/null || true
kubectl get pods -n monitoring 2>/dev/null || true
kubectl get pods -n otel-shop 2>/dev/null || true
