"""Validate YAML syntax and required metadata in the Kubernetes labs."""

from pathlib import Path

import yaml

NON_K8S_YAML = {
    "monitoring-values.yaml",
    "kube-prometheus-stack-values.yaml",
    "datasources.yaml",
    "kustomization.yaml",
}


def main():
    paths = sorted(Path("labs").rglob("*.yaml"))
    checked = 0
    for path in paths:
        if path.name in NON_K8S_YAML:
            yaml.safe_load(path.read_text())
            continue
        for document in yaml.safe_load_all(path.read_text()):
            if not isinstance(document, dict) or not all(
                key in document for key in ("apiVersion", "kind", "metadata")
            ):
                raise ValueError(f"Invalid Kubernetes resource in {path}")
            checked += 1
    print(f"Validated {checked} Kubernetes lab resources")


if __name__ == "__main__":
    main()
