#!/usr/bin/env bash
# Configure containerd on ONE node to trust a private registry CA.
#
# Run this on each Kubernetes node, as root (or with sudo):
#   sudo ./trust-harbor-ca.sh /path/to/harbor-ca.crt
#   sudo REGISTRY=10.20.30.160 ./trust-harbor-ca.sh harbor-ca.crt
#
# What it changes:
#   /etc/containerd/certs.d/<registry>/ca.crt
#   /etc/containerd/certs.d/<registry>/hosts.toml
#   /etc/containerd/config.toml (adds or updates registry.config_path)
#
# It restarts containerd. Existing containers normally keep running, but expect
# a brief container-runtime disruption. Use only on a lab cluster you control.
set -euo pipefail

REGISTRY="${REGISTRY:-10.20.30.160}"
CA_FILE="${1:-}"
CONTAINERD_CONFIG="${CONTAINERD_CONFIG:-/etc/containerd/config.toml}"
CERTS_ROOT="${CERTS_ROOT:-/etc/containerd/certs.d}"
REGISTRY_DIR="$CERTS_ROOT/$REGISTRY"

usage() {
  cat <<EOF
Usage: sudo REGISTRY=<host> $0 <ca.crt>

Arguments:
  ca.crt   PEM-encoded CA certificate that signed the registry certificate

Environment:
  REGISTRY            Registry host and optional port (default: 10.20.30.160)
  CONTAINERD_CONFIG   containerd config path (default: /etc/containerd/config.toml)
  CERTS_ROOT          containerd certs.d root (default: /etc/containerd/certs.d)
  SKIP_RESTART        Set to 1 to write files without restarting containerd
EOF
}

if [[ -z "$CA_FILE" || ! -f "$CA_FILE" ]]; then
  usage >&2
  exit 2
fi

if [[ "$(id -u)" -ne 0 ]]; then
  echo "This script must run as root. Use sudo." >&2
  exit 1
fi

if ! command -v openssl >/dev/null 2>&1; then
  echo "openssl is required to validate the CA certificate." >&2
  exit 1
fi

if ! openssl x509 -in "$CA_FILE" -noout >/dev/null 2>&1; then
  echo "$CA_FILE is not a valid PEM certificate." >&2
  exit 2
fi

if [[ ! -f "$CONTAINERD_CONFIG" ]]; then
  echo "containerd config not found: $CONTAINERD_CONFIG" >&2
  exit 1
fi

echo "==> Certificate"
openssl x509 -in "$CA_FILE" -noout -subject -issuer -dates | sed 's/^/    /'

echo "==> Writing registry certificate configuration"
install -d -m 0755 "$REGISTRY_DIR"
install -m 0644 "$CA_FILE" "$REGISTRY_DIR/ca.crt"

cat >"$REGISTRY_DIR/hosts.toml" <<EOF
server = "https://$REGISTRY"

[host."https://$REGISTRY"]
  capabilities = ["pull", "resolve"]
  ca = "$REGISTRY_DIR/ca.crt"
EOF

echo "    $REGISTRY_DIR/ca.crt"
echo "    $REGISTRY_DIR/hosts.toml"

registry_section='[plugins."io.containerd.grpc.v1.cri".registry]'

if grep -qF "$registry_section" "$CONTAINERD_CONFIG"; then
  if awk -v sec="$registry_section" '
    $0 == sec { inside = 1; next }
    inside && /^\[/ { inside = 0 }
    inside && /^[[:space:]]*config_path[[:space:]]*=/ { found = 1 }
    END { exit(found ? 0 : 1) }
  ' "$CONTAINERD_CONFIG" && grep -A20 -F "$registry_section" "$CONTAINERD_CONFIG" | grep -qF "$CERTS_ROOT"; then
    echo "==> containerd config_path already references $CERTS_ROOT"
  else
    echo "==> Updating $CONTAINERD_CONFIG"
    backup="$CONTAINERD_CONFIG.bak.$(date +%Y%m%d%H%M%S)"
    cp -a "$CONTAINERD_CONFIG" "$backup"
    echo "    backup: $backup"

    tmp="$(mktemp)"
    awk -v sec="$registry_section" -v path="$CERTS_ROOT" '
      BEGIN { inserted = 0; inside = 0 }
      $0 == sec {
        print
        print "  config_path = \"" path "\""
        inside = 1
        inserted = 1
        next
      }
      inside && /^\[/ { inside = 0 }
      inside && /^[[:space:]]*config_path[[:space:]]*=/ { next }
      { print }
      END {
        if (!inserted) {
          print ""
          print sec
          print "  config_path = \"" path "\""
        }
      }
    ' "$CONTAINERD_CONFIG" >"$tmp"
    cat "$tmp" >"$CONTAINERD_CONFIG"
    rm -f "$tmp"
  fi
else
  echo "==> Registry section missing; appending it to $CONTAINERD_CONFIG"
  backup="$CONTAINERD_CONFIG.bak.$(date +%Y%m%d%H%M%S)"
  cp -a "$CONTAINERD_CONFIG" "$backup"
  echo "    backup: $backup"
  cat >>"$CONTAINERD_CONFIG" <<EOF

$registry_section
  config_path = "$CERTS_ROOT"
EOF
fi

echo "==> Validating containerd configuration"
if command -v containerd >/dev/null 2>&1; then
  containerd config dump >/dev/null
fi

if [[ "${SKIP_RESTART:-0}" == "1" ]]; then
  echo "==> SKIP_RESTART=1, not restarting containerd"
  exit 0
fi

echo "==> Restarting containerd"
systemctl restart containerd
systemctl is-active containerd >/dev/null
echo "    containerd is active"

echo
echo "Done on this node. Repeat on every Kubernetes node, then:"
echo "  kubectl rollout restart deployment/frontend deployment/checkout deployment/inventory deployment/payment -n otel-shop"
