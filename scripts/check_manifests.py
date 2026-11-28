"""Validate YAML syntax and required metadata across all Kubernetes steps and standalone labs."""

from pathlib import Path

import yaml

NON_K8S_YAML = {
    "monitoring-values.yaml",
    "kube-prometheus-stack-values.yaml",
    "longhorn-values.yaml",
    "velero-values.yaml",
    "datasources.yaml",
    "kustomization.yaml",
    "fleet.yaml",
}


def iter_yaml_files(root: Path):
    step_dirs = sorted(p for p in root.glob("[0-9][0-9]-*") if p.is_dir())
    standalone_dirs = [
        p for p in (root / "ai-rag-platform", root / "cka-ckad-cks-study") if p.is_dir()
    ]
    for base in (*step_dirs, *standalone_dirs):
        for path in sorted(base.rglob("*.yaml")):
            # Helm charts contain Go templates rather than raw Kubernetes YAML.
            if "charts" in path.relative_to(base).parts:
                continue
            yield path


def main():
    checked = 0
    for path in iter_yaml_files(Path(".")):
        if path.name in NON_K8S_YAML or "values" in path.parts:
            yaml.safe_load(path.read_text())
            continue
        for document in yaml.safe_load_all(path.read_text()):
            if not isinstance(document, dict) or not all(
                key in document for key in ("apiVersion", "kind", "metadata")
            ):
                raise ValueError(f"Invalid Kubernetes resource in {path}")
            checked += 1
    print(f"Validated {checked} Kubernetes manifests")


if __name__ == "__main__":
    main()
