# Architecture Diagrams (draw.io)

Editable `.drawio` architecture diagrams live alongside the areas they describe:

| Diagram | Covers |
|---|---|
| [`platform-roadmap.drawio`](platform-roadmap.drawio) | End-to-end Step 01 → Step 07 CKA learning progression + standalone `ai-rag-platform/` |
| [`../../03-observability-manual/diagrams/observability-architecture.drawio`](../../03-observability-manual/diagrams/observability-architecture.drawio) | Step 03 manual observability stack (RustFS, Prometheus, Thanos, Alloy, Grafana, Jaeger) |
| [`../../05-gitops-argocd-flux/diagrams/gitops-and-kyverno.drawio`](../../05-gitops-argocd-flux/diagrams/gitops-and-kyverno.drawio) | Step 04 Kyverno admission control & Step 05 Argo CD / Flux reconciliation |

## Opening and editing with draw.io MCP

Workspace MCP configuration is in [`../../.vscode/mcp.json`](../../.vscode/mcp.json)
using `@drawio/mcp`. In VS Code:

1. Open `.vscode/mcp.json` and click **Start** on the `drawio` server (trust it
   when prompted).
2. Ask Copilot Chat to open, inspect, or edit any `.drawio` file in this
   repository (using `list_pages`, `get_page`, `set_page`, or `open_drawio_xml`).
3. You can also open any `.drawio` file directly in
   [app.diagrams.net](https://app.diagrams.net/) or the VS Code Draw.io
   Integration extension.
