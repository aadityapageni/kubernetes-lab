# Architecture Diagrams (draw.io)

This directory stores editable `.drawio` architecture diagrams for the
Kubernetes learning platform.

| Diagram | Covers |
|---|---|
| [`platform-roadmap.drawio`](platform-roadmap.drawio) | End-to-end Step 0 → Step 7 CKA learning progression |
| [`observability-architecture.drawio`](observability-architecture.drawio) | Step 2 manual observability stack (RustFS, Prometheus, Thanos, Alloy, Grafana, Jaeger) |
| [`gitops-and-kyverno.drawio`](gitops-and-kyverno.drawio) | Step 3 Kyverno admission control & Step 4 Argo CD / Flux reconciliation |

## Opening and editing with draw.io MCP

Workspace MCP configuration is in [`../.vscode/mcp.json`](../.vscode/mcp.json)
using `@drawio/mcp`. In VS Code:

1. Open `.vscode/mcp.json` and click **Start** on the `drawio` server (trust it
   when prompted).
2. Ask Copilot Chat to open, inspect, or edit any `.drawio` file in this
   folder (using `list_pages`, `get_page`, `set_page`, or `open_drawio_xml`).
3. You can also open any `.drawio` file directly in
   [app.diagrams.net](https://app.diagrams.net/) or the VS Code Draw.io
   Integration extension.
