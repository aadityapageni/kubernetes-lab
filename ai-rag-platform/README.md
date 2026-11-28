# Kubernetes AI / RAG Lab

A self-hosted Retrieval-Augmented Generation (RAG) platform for the `kubernetes-lab` repository. Documents are uploaded to a small FastAPI service running in Kubernetes, indexed in **Qdrant** (also in Kubernetes), and questions are answered by the **existing Ollama instance on the Proxmox GPU host**. Ollama is *not* redeployed, and no GPU or driver work is part of this lab.

> **How to use this document.** All manifests, application source code, and helper scripts are split into dedicated folders under `ai-rag-platform/` (`manifests/`, `app/`, and `scripts/` — see [Part 8 – File reference](#part-8--file-reference)). Follow the deployment steps in [Part 4](#part-4--deployment-walkthrough).

> **Validation status.** The Python code, tests, manifests and the connectivity-check script were run and checked while this guide was written (details in [Part 9](#part-9--what-was-verified-and-what-was-not)). The lab has *not* been run against your live cluster, your Ollama host, or Open WebUI, so expect to adjust the placeholders and (rarely) cluster-specific settings.

---

## Contents

1. [Architecture overview](#part-1--architecture-overview)
2. [Concepts: how the pieces work](#part-2--concepts-how-the-pieces-work)
3. [Prerequisites, layout and configuration](#part-3--prerequisites-layout-and-configuration)
4. [Deployment walkthrough (steps 1–11)](#part-4--deployment-walkthrough)
5. [Testing and API reference](#part-5--testing-and-api-reference)
6. [Operations: troubleshooting, security, backup, resources, cleanup](#part-6--operations)
7. [Optional: Open WebUI integration options](#part-7--open-webui-integration-options)
8. [File reference](#part-8--file-reference)
9. [What was verified and what was not](#part-9--what-was-verified-and-what-was-not)

---

## Part 1 – Architecture overview

```mermaid
flowchart TB
    user([User / curl])

    subgraph k8s["Kubernetes cluster - namespace ai-lab"]
        webui["Open WebUI<br/>(optional, stage 4)"]
        api["RAG API<br/>FastAPI Deployment<br/>:8080"]
        qdrant[("Qdrant StatefulSet<br/>:6333<br/>PVC storage-qdrant-0")]
        cfg["ConfigMap ollama-config<br/>Secret ai-lab-secrets"]
    end

    subgraph pve["Proxmox host (outside Kubernetes)"]
        ollama["Ollama :11434<br/>chat model + embedding model"]
        gpu[["GPU"]]
    end

    user -- "kubectl port-forward" --> api
    user -. "optional" .-> webui
    webui -. "custom integration only<br/>(Part 7)" .-> api
    webui -. "direct chat, no RAG" .-> ollama
    api -- "HTTP + api-key<br/>vectors and metadata" --> qdrant
    api -- "HTTP /api/embed, /api/chat" --> ollama
    ollama --- gpu
    cfg -. "env vars" .-> api
    cfg -. "env vars" .-> qdrant
```

### Ingest and query flows

```mermaid
sequenceDiagram
    autonumber
    participant U as User
    participant A as RAG API
    participant O as Ollama (Proxmox)
    participant Q as Qdrant

    Note over U,Q: POST /ingest
    U->>A: multipart file (PDF, DOCX, TXT, MD)
    A->>A: extract text, split into chunks
    A->>O: POST /api/embed (all chunks, in batches)
    O-->>A: one vector per chunk
    A->>Q: create collection and index if missing
    A->>Q: delete old chunks of this document, upsert new points
    A-->>U: document_id, chunk count

    Note over U,Q: POST /query
    U->>A: {"question": "..."}
    A->>O: POST /api/embed (the question)
    O-->>A: query vector
    A->>Q: POST /points/search (top_k nearest chunks)
    Q-->>A: chunks + scores + metadata
    A->>O: POST /api/chat (system prompt + numbered context + question)
    O-->>A: generated answer
    A-->>U: answer + sources (file, page, score, snippet)
```

### Who talks to whom

| From | To | Protocol / address | Purpose |
| --- | --- | --- | --- |
| You | RAG API | `kubectl port-forward svc/rag-api 8080:8080`, HTTP, bearer token | Upload documents, ask questions |
| RAG API | Qdrant | HTTP `http://qdrant:6333` (ClusterIP DNS name), `api-key` header | Store and search vectors |
| RAG API | Ollama | HTTP `OLLAMA_BASE_URL` (Proxmox host IP) | Embeddings and chat |
| Connectivity Job | Ollama | HTTP `OLLAMA_BASE_URL` | One-off network and model check |
| Open WebUI (optional) | Ollama | HTTP `OLLAMA_BASE_URL` | Plain chat (no RAG over your documents) |
| Open WebUI (optional) | RAG API | HTTP `http://rag-api.ai-lab.svc.cluster.local:8080` | Only after the custom integration in Part 7 |

Nothing is exposed outside the cluster: all Services are `ClusterIP`, and you reach them with `kubectl port-forward`. Ollama on Proxmox is reachable only from the networks you allow in its firewall.

### Why each component exists

| Component | Why it exists |
| --- | --- |
| **Ollama (existing, Proxmox)** | Runs the models on the GPU. It does two jobs: *embeddings* (text → numbers, for search) and *chat* (text → answer). Keeping it on the host means no GPU plumbing in Kubernetes. |
| **Qdrant (Kubernetes)** | A database specialised in "find the stored vectors closest to this vector". It persists chunk text, metadata and vectors on a PersistentVolume. |
| **RAG API (Kubernetes)** | The glue and the only place with RAG logic: parsing files, chunking, calling the embedding model, searching Qdrant, building the prompt, calling the chat model, returning sources. |
| **Open WebUI (optional)** | A ready-made chat UI. It does not know about your RAG API unless you integrate it (Part 7). |

---

## Part 2 – Concepts: how the pieces work

The running example below is a question about a company handbook PDF: *"How long must the Aurora rollback take?"*

**LLM inference.** A large language model predicts the next token (word piece) given all the previous tokens, over and over, until it has produced an answer. Running that prediction is *inference*. It is the GPU-heavy part, and it happens in Ollama. A chat model only knows what was in its training data plus whatever text is in the current prompt. It has never seen your handbook, and it can invent plausible but wrong answers when it lacks information.

**Embeddings.** An *embedding model* is a different, smaller model that turns a piece of text into a fixed-length list of numbers (a vector, for example 768 numbers for `nomic-embed-text`). Texts with similar meaning end up with similar vectors, so "rollback duration" and "must be completed within 45 minutes" land near each other even though they share few words. Embeddings are produced by Ollama's `/api/embed` endpoint. The chat model and the embedding model are separate models and both must be installed.

**Vector database.** A vector database (Qdrant) stores vectors together with a *payload* (here: the chunk text, file name, page, chunk index, document id) and can quickly answer: "which stored vectors are closest to this query vector?" Closeness is measured with a *distance metric*; this lab uses cosine similarity, so scores near 1.0 mean "very similar".

**Document chunking.** Documents are too long to embed or to paste into a prompt whole, and one vector for a 50-page PDF would blur all topics together. So the API cuts each document into *chunks* (default 1000 characters) that each carry roughly one idea. Consecutive chunks *overlap* (default 200 characters) so a sentence cut at a boundary still appears whole in at least one chunk. Smaller chunks give more precise matches but less context per match; larger chunks the opposite.

**Retrieval.** At question time the API embeds the question with the *same* embedding model, asks Qdrant for the `top_k` nearest chunks, and gets them back with their scores. This step finds the relevant passages; it does not generate any text.

**Context injection.** The retrieved chunks are pasted into the prompt as numbered excerpts, followed by the question, with a system instruction to answer only from them and to cite `[1]`, `[2]`. This is how a model that never saw your document can answer from it: the relevant text is *in the prompt*. The model's context window limits how much can be injected (`OLLAMA_NUM_CTX`, default 4096 tokens here; Ollama silently truncates what does not fit, which is why the defaults keep the prompt small).

**RAG (Retrieval-Augmented Generation).** The whole pattern: *retrieve* relevant chunks, *inject* them as context, *generate* an answer with the LLM, and *return the sources* so you can check it. The model stays unchanged; only the prompt changes per question. RAG reduces, but does not eliminate, wrong answers: if retrieval misses the right chunk, the model answers from the wrong text (or says it could not find the answer).

The same question end to end:

1. The handbook was ingested earlier as 2 chunks, each stored with its vector.
2. The question is embedded to a vector.
3. Qdrant returns the chunk "…The Aurora rollback must be completed within 45 minutes." (page 2) as the nearest match.
4. The prompt sent to the chat model contains that chunk as `[1]` plus the question.
5. The model answers "Within 45 minutes [1]", and the API returns it with the source file, page and score.

---

## Part 3 – Prerequisites, layout and configuration

### Prerequisites

| Need | Notes |
| --- | --- |
| Kubernetes cluster and `kubectl` access | Any recent version. Nodes must be able to reach the Proxmox host over the network. |
| A StorageClass for Qdrant | The manifests use `local-path` (the repository's `01-cluster-foundation/manifests/local-path-storage.yaml` creates it). Change `storageClassName` in `manifests/03-qdrant/qdrant.yaml` and `manifests/05-open-webui/open-webui.yaml` if your cluster uses something else. |
| Ollama on the Proxmox host | Already running, with a chat model and an embedding model pulled. |
| Docker or Podman | To build and push the RAG API image. |
| A container registry the cluster can pull from | For example GHCR (`ghcr.io/aadityapageni/rag-api`), which the repository's CI already uses. You choose the name; see step 7. |
| Python 3.12 (optional) | Only to run the unit tests locally. |
| `openssl`, `curl` | For generating secrets and testing. |

### Repository layout

Separated into dedicated folders for Kubernetes manifests, the RAG API application, and helper/operational scripts (matching the repository's existing conventions: tests in `tests/`, `requirements-dev.txt`, `.dockerignore`, a Kustomize file per stage, namespace-scoped manifests, uid 10001 non-root containers, `local-path` storage, images pinned by digest).

```text
ai-rag-platform/
├── README.md                             <- this document
├── manifests/
│   ├── 01-base/
│   │   ├── namespace.yaml                namespace ai-lab
│   │   ├── ollama-config.yaml            ConfigMap: Ollama URL and model names (PLACEHOLDER inside)
│   │   └── kustomization.yaml
│   ├── 02-connectivity/
│   │   └── ollama-check.yaml             Job: reachability, models, embedding test
│   ├── 03-qdrant/
│   │   ├── qdrant.yaml                   Services, StatefulSet + PVC, NetworkPolicy
│   │   └── kustomization.yaml
│   ├── 04-rag-api/
│   │   ├── deployment.yaml               ConfigMap, Deployment, Service
│   │   └── kustomization.yaml            <- your registry/image goes here
│   └── 05-open-webui/
│       ├── open-webui.yaml               optional
│       └── kustomization.yaml
├── app/
│   ├── Dockerfile
│   ├── main.py
│   ├── requirements.txt
│   ├── requirements-dev.txt
│   ├── .dockerignore
│   └── tests/
│       ├── conftest.py
│       └── test_main.py
└── scripts/
    ├── create-secrets.sh                 generate ai-lab-secrets imperatively
    ├── check-ollama.sh                   re-run the ollama-check Job and print logs
    ├── validate-manifests.sh             render all Kustomize stages (+ kubeconform if installed)
    ├── backup-qdrant.sh                  create & download a Qdrant snapshot
    ├── restore-qdrant.sh                 upload & restore a Qdrant snapshot
    ├── make_sample_pdf.py                dependency-free sample PDF generator
    └── rag-pipe-function.py              optional Open WebUI integration example (Part 7)
```

`scripts/check_manifests.py` scans all step directories and `ai-rag-platform/`, so all 13 Kubernetes resources in `manifests/` are validated automatically. The CI workflow does not run this lab's Python tests; an optional snippet is in [Part 6](#ci-optional).

### Configuration reference

**Cluster-wide values** (`manifests/01-base/ollama-config.yaml`, ConfigMap `ollama-config`):

| Variable | Example | Meaning |
| --- | --- | --- |
| `OLLAMA_BASE_URL` | `http://YOUR_OLLAMA_HOST:11434` | **Placeholder.** Address of the Proxmox host as seen from the Kubernetes nodes. Never `localhost`. |
| `OLLAMA_CHAT_MODEL` | `qwen2.5:3b` | Chat model name exactly as `ollama list` prints it. Example only. |
| `OLLAMA_EMBED_MODEL` | `nomic-embed-text` | Embedding model. Example only. A bare name means `:latest`. |

**RAG API settings** (`manifests/04-rag-api/deployment.yaml`, ConfigMap `rag-api-config`; all optional, defaults shown):

| Variable | Default | Meaning |
| --- | --- | --- |
| `QDRANT_URL` | `http://qdrant:6333` | Qdrant REST endpoint. |
| `QDRANT_COLLECTION` | `documents` | Collection name. Change it when you change embedding model (vector size differs). |
| `CHUNK_SIZE` / `CHUNK_OVERLAP` | `1000` / `200` | Characters per chunk / shared between neighbours. Overlap must be smaller than size. |
| `TOP_K` | `4` | Chunks retrieved per question (request can override, 1–20). |
| `SCORE_THRESHOLD` | unset | Drop hits below this cosine score (request can override). |
| `MAX_UPLOAD_MB` | `20` | Upload size limit. |
| `MAX_CHUNKS_PER_DOCUMENT` | `2000` | Refuse documents that would create more chunks. |
| `OLLAMA_TIMEOUT_SECONDS` | `300` | Timeout for embedding and chat calls (first call may load a model onto the GPU). |
| `OLLAMA_NUM_CTX` | `4096` | Context window requested from Ollama. |
| `OLLAMA_TEMPERATURE` | `0.2` | Lower = more literal answers. |
| `EMBED_BATCH_SIZE` | `16` | Chunks per embedding request. |
| `EMBED_DOC_PREFIX` / `EMBED_QUERY_PREFIX` | empty | Task prefixes some embedding models expect. For `nomic-embed-text` use `search_document: ` and `search_query: `. Set before ingesting, and re-ingest if you change them. |
| `QDRANT_TIMEOUT_SECONDS` | `30` | Timeout for Qdrant calls. |
| `LOG_LEVEL` | `INFO` | Python log level. |

**Secrets** (`ai-lab-secrets`, created from the command line in step 6, never committed):

| Key | Used by | Meaning |
| --- | --- | --- |
| `QDRANT_API_KEY` | Qdrant, RAG API | Qdrant requires this key on every API call (except health endpoints). |
| `RAG_API_TOKEN` | RAG API (`API_TOKEN`) | Bearer token for `/models`, `/ingest`, `/query`. Empty value disables authentication. |
| `WEBUI_SECRET_KEY` | Open WebUI | Session signing key. |

---

## Part 4 – Deployment walkthrough

Run all commands from the repository root unless noted.

### Step 1 – Verify the Kubernetes cluster

```bash
kubectl cluster-info
kubectl get nodes -o wide          # note the INTERNAL-IP / subnet of the nodes: you need it in step 3
kubectl get storageclass           # expect "local-path"
```

If `local-path` is missing and you want to use the repository's example provisioner: `kubectl apply -f 01-cluster-foundation/manifests/local-path-storage.yaml`. Otherwise edit `storageClassName` in the manifests as noted above.

### Step 2 – Verify Ollama on the Proxmox host

Run on the **Proxmox host**:

```bash
systemctl status ollama --no-pager
ollama list                                     # note the exact model names
curl -s http://localhost:11434/api/version
curl -s http://localhost:11434/api/embed \
  -d '{"model":"nomic-embed-text","input":"hello"}' | head -c 200; echo
```

Both a chat model and an embedding model must be listed. Put their names (as printed by `ollama list`) into `manifests/01-base/ollama-config.yaml` in step 4. Do not reinstall Ollama or touch GPU settings.

### Step 3 – Make Ollama reachable from the cluster

**Network requirements**

- Ollama must listen on an address the Kubernetes nodes can reach. By default it listens on `127.0.0.1` only, which pods can never reach.
- The host firewall must allow TCP 11434 **from your cluster's source addresses only**.
- Do not expose Ollama publicly (no port forward on the router, no public IP binding), and do not use `localhost` in any pod. Inside a pod, `localhost` is the pod itself.
- Ollama has no authentication. Network restriction *is* its security.

**Make Ollama listen on the network** (on the Proxmox host; it runs as a systemd service):

```bash
sudo systemctl edit ollama
```

Add, save, and exit:

```ini
[Service]
Environment="OLLAMA_HOST=0.0.0.0:11434"
```

```bash
sudo systemctl daemon-reload
sudo systemctl restart ollama
ss -ltnp | grep 11434              # expect 0.0.0.0:11434 (or *:11434), not 127.0.0.1:11434
```

Binding to one specific host IP instead of `0.0.0.0` (for example the address on the bridge your nodes use) is tighter. The Ollama CLI also reads `OLLAMA_HOST`, so run `OLLAMA_HOST=<that-ip>:11434 ollama list` afterwards.

**Allow only the cluster.** Which source address Ollama sees depends on your CNI. With Cilium or most CNIs, traffic from pods to an external address is masqueraded, so Ollama sees the **node IPs**. Allow the node subnet (from step 1). If your CNI routes pod IPs without masquerading, allow the pod CIDR as well. If your Kubernetes nodes are VMs on this same Proxmox host, they reach it through the host's address on the VM bridge.

With the Proxmox firewall: enable it at *Datacenter → Firewall*, then add a node-level rule (*Node → Firewall → Add*): Direction `in`, Action `ACCEPT`, Protocol `tcp`, Destination port `11434`, Source your node subnet. Equivalent in `/etc/pve/nodes/<nodename>/host.fw`:

```ini
[RULES]
IN ACCEPT -source 192.168.1.0/24 -p tcp -dport 11434 # Ollama from Kubernetes nodes
```

(Replace the subnet. Enabling a firewall can lock you out of SSH or the web UI if the rules do not allow them; make sure your management access is allowed first.) Using plain `nftables`/`iptables` instead is equally fine.

**Verify from outside the host** (from any node or machine in the allowed subnet):

```bash
curl -s --max-time 5 http://<PROXMOX_IP>:11434/api/version
```

### Step 4 – Deploy namespace and configuration

Edit `ai-rag-platform/manifests/01-base/ollama-config.yaml`: replace `YOUR_OLLAMA_HOST` with the Proxmox host IP or DNS name, and set the two model names to ones you have.

```bash
grep -n "OLLAMA_" ai-rag-platform/manifests/01-base/ollama-config.yaml
kubectl kustomize ai-rag-platform/manifests/01-base       # review the rendered output
kubectl apply -k ai-rag-platform/manifests/01-base
kubectl get ns ai-lab
kubectl get configmap ollama-config -n ai-lab -o yaml
```

### Step 5 – Test Ollama connectivity from inside Kubernetes

Run the helper script (or run the `kubectl` commands below manually):

```bash
./ai-rag-platform/scripts/check-ollama.sh
```

Manual equivalent:

```bash
kubectl delete job ollama-check -n ai-lab --ignore-not-found
kubectl apply -f ai-rag-platform/manifests/02-connectivity/ollama-check.yaml
kubectl wait --for=condition=complete job/ollama-check -n ai-lab --timeout=180s
kubectl logs job/ollama-check -n ai-lab
```

Expected output:

```text
Target: http://192.168.1.50:11434
--- 1/3 reachability: GET /api/version
{"version":"0.x.y"}
--- 2/3 models: GET /api/tags
OK   model installed: qwen2.5:3b
OK   model installed: nomic-embed-text:latest
--- 3/3 embeddings: POST /api/embed (nomic-embed-text)
OK   embedding returned
All Ollama checks passed.
```

If the Job fails (`kubectl wait` times out or reports failure), read the logs: the failing step tells you whether it is the network (step 1), a missing model (step 2) or the model (step 3). See [Troubleshooting](#troubleshooting). Do not continue until this passes.

Ad-hoc check from a throwaway pod (same network path, any time):

```bash
kubectl run ollama-debug -n ai-lab --rm -it --restart=Never \
  --image=curlimages/curl:8.11.1 -- \
  curl -sS --max-time 10 http://<PROXMOX_IP>:11434/api/tags
```

### Step 6 – Create secrets and deploy Qdrant

Secrets are created from the command line so no credential is ever committed (or use `./ai-rag-platform/scripts/create-secrets.sh`):

```bash
kubectl create secret generic ai-lab-secrets -n ai-lab \
  --from-literal=QDRANT_API_KEY="$(openssl rand -hex 32)" \
  --from-literal=RAG_API_TOKEN="$(openssl rand -hex 32)" \
  --from-literal=WEBUI_SECRET_KEY="$(openssl rand -hex 32)"
```

To disable the RAG API's bearer-token check (not recommended), use `--from-literal=RAG_API_TOKEN=` (empty) or `DISABLE_RAG_AUTH=true ./ai-rag-platform/scripts/create-secrets.sh`.

Optional: pick a different Qdrant volume size **before the first deploy** by adding this to `manifests/03-qdrant/kustomization.yaml` (or edit `storage: 10Gi` in `manifests/03-qdrant/qdrant.yaml`):

```yaml
patches:
  - target:
      kind: StatefulSet
      name: qdrant
    patch: |-
      - op: replace
        path: /spec/volumeClaimTemplates/0/spec/resources/requests/storage
        value: 50Gi
```

Deploy and verify:

```bash
kubectl apply -k ai-rag-platform/manifests/03-qdrant
kubectl rollout status statefulset/qdrant -n ai-lab --timeout=180s
kubectl get pods,pvc,svc -n ai-lab -l app=qdrant
kubectl logs statefulset/qdrant -n ai-lab --tail=20
```

Expect `qdrant-0` `1/1 Running`, a `Bound` PVC named `storage-qdrant-0`, and Services `qdrant` (ClusterIP) and `qdrant-headless`.

Check Qdrant health (the NetworkPolicy only allows the RAG API pods in, but `port-forward` works because it originates from the node):

```bash
kubectl port-forward -n ai-lab svc/qdrant 6333:6333 &
QKEY=$(kubectl get secret ai-lab-secrets -n ai-lab -o jsonpath='{.data.QDRANT_API_KEY}' | base64 -d)
curl -s http://localhost:6333/readyz; echo                       # health endpoints need no key
curl -s -H "api-key: $QKEY" http://localhost:6333/collections    # {"result":{"collections":[]},...}
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:6333/collections   # 401 without the key
kill %1
```

### Step 7 – Build and publish the RAG API image

Run the unit tests first (see [Part 5](#unit-tests)). Then build and push. **Substitute your own registry and image name** wherever you see `registry.example.com/YOUR_NAMESPACE/rag-api`; for GHCR that would be `ghcr.io/aadityapageni/rag-api`.

```bash
IMAGE=registry.example.com/YOUR_NAMESPACE/rag-api:1.0.0

podman build -t "$IMAGE" ai-rag-platform/app
podman push "$IMAGE" --digestfile /tmp/rag-api.digest
cat /tmp/rag-api.digest            # sha256:<64 hex characters>
```

With Docker: `docker build -t "$IMAGE" ai-rag-platform/app && docker push "$IMAGE"`; the push output prints `digest: sha256:...`.

Check the container really runs as non-root: `podman run --rm --entrypoint id "$IMAGE"` should print `uid=10001`.

The cluster nodes must be able to pull the image. For a private registry:

```bash
kubectl create secret docker-registry regcred -n ai-lab \
  --docker-server=registry.example.com --docker-username=... --docker-password=...
```

and add `imagePullSecrets: [{name: regcred}]` under `spec.template.spec` in `manifests/04-rag-api/deployment.yaml`.

### Step 8 – Deploy the RAG API

Edit `ai-rag-platform/manifests/04-rag-api/kustomization.yaml`, the only place the image is set:

```yaml
images:
  - name: rag-api
    newName: registry.example.com/YOUR_NAMESPACE/rag-api   # your registry and image
    digest: sha256:<digest from step 7>                     # replaces newTag; immutable
```

(A tag such as `newTag: "1.0.0"` also works, but a digest guarantees the exact image you tested.)

```bash
kubectl kustomize ai-rag-platform/manifests/04-rag-api | grep "image:"     # must show your image, not rag-api:dev
kubectl apply -k ai-rag-platform/manifests/04-rag-api
kubectl rollout status deployment/rag-api -n ai-lab --timeout=180s
kubectl get pods -n ai-lab -l app=rag-api
kubectl logs deployment/rag-api -n ai-lab --tail=20
```

The pod becomes `Ready` only when both Qdrant and Ollama answer `/readyz`. If it stays `0/1`, see [Troubleshooting](#troubleshooting).

Open a port-forward in a **separate terminal** and keep it running for steps 9 and 10:

```bash
kubectl port-forward -n ai-lab svc/rag-api 8080:8080
```

Back in your working terminal:

```bash
export RAG=http://localhost:8080
export TOKEN=$(kubectl get secret ai-lab-secrets -n ai-lab -o jsonpath='{.data.RAG_API_TOKEN}' | base64 -d)
curl -s $RAG/healthz; echo
curl -s $RAG/readyz; echo
curl -s -H "Authorization: Bearer $TOKEN" $RAG/models | python3 -m json.tool
```

### Step 9 – Test document ingestion

Create a sample PDF (no extra tools needed) and a sample Markdown file:

```bash
python3 ai-rag-platform/scripts/make_sample_pdf.py sample.pdf

cat > sample.md <<'EOF'
# Lab notes
The lab cluster uses Cilium for networking.
Backups of Qdrant snapshots are copied off the node every night.
EOF

curl -sS -H "Authorization: Bearer $TOKEN" -F "file=@sample.pdf" $RAG/ingest | python3 -m json.tool
curl -sS -H "Authorization: Bearer $TOKEN" -F "file=@sample.md"  $RAG/ingest | python3 -m json.tool
```

Example response:

```json
{
  "document_id": "eb00f1be5258d91ae042f765dadebaa1a26812fd6f38d447ec46a509ee284b3e",
  "filename": "sample.pdf",
  "chunks": 2,
  "characters": 288,
  "collection": "documents",
  "embedding_model": "nomic-embed-text",
  "embedding_dimensions": 768
}
```

`document_id` is the SHA-256 of the file. Uploading the same file again **replaces** its chunks instead of duplicating them. First ingestion can take a while because Ollama may need to load the embedding model.

### Step 10 – Test question answering

```bash
curl -sS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"question": "How long must the Aurora rollback take?"}' \
  $RAG/query | python3 -m json.tool
```

Example response (the answer wording depends on your model; sources and structure are fixed):

```json
{
  "answer": "The Aurora rollback must be completed within 45 minutes [1].",
  "model": "qwen2.5:3b",
  "sources": [
    {
      "document_id": "eb00f1be5258d91ae042f765dadebaa1a26812fd6f38d447ec46a509ee284b3e",
      "filename": "sample.pdf",
      "chunk_index": 1,
      "page": 2,
      "score": 0.74,
      "snippet": "Escalation policy\nPage the on-call engineer first, then the platform lead.\nThe Aurora rollback must be completed within 45 minutes."
    },
    {
      "document_id": "eb00f1be5258d91ae042f765dadebaa1a26812fd6f38d447ec46a509ee284b3e",
      "filename": "sample.pdf",
      "chunk_index": 0,
      "page": 1,
      "score": 0.61,
      "snippet": "Project Aurora - Operations Handbook\nAurora is the internal codename for the storage migration.\nThe migration window is every second Saturday at 02:00 UTC."
    }
  ]
}
```

Check that the answer is grounded: the cited `[1]` refers to the first entry of `sources`. A question with nothing relevant (or an empty index) returns "I could not find anything relevant…" with `"sources": []` without calling the chat model.

### Step 11 – Optional: deploy Open WebUI

Only if you want a chat UI. Read [Part 7](#part-7--open-webui-integration-options) first: deploying it gives you a UI for plain Ollama chat. It does **not** automatically use the RAG API.

```bash
kubectl apply -k ai-rag-platform/manifests/05-open-webui
kubectl rollout status deployment/open-webui -n ai-lab --timeout=600s
kubectl port-forward -n ai-lab svc/open-webui 3000:8080
# open http://localhost:3000 and create the admin account immediately
```

---

## Part 5 – Testing and API reference

### Everyday checks

```bash
kubectl get all,pvc,networkpolicy -n ai-lab
kubectl get events -n ai-lab --sort-by=.lastTimestamp | tail -20
kubectl logs deployment/rag-api -n ai-lab --tail=50
kubectl logs statefulset/qdrant -n ai-lab --tail=50
kubectl describe pod -n ai-lab -l app=rag-api | tail -30

# Ollama reachability, from inside the RAG API pod itself
kubectl exec -n ai-lab deploy/rag-api -- python -c \
  "import httpx,os; print(httpx.get(os.environ['OLLAMA_BASE_URL']+'/api/tags',timeout=10).text)"

# Installed vs configured models, through the API
curl -s -H "Authorization: Bearer $TOKEN" $RAG/models | python3 -m json.tool
```

### Qdrant: what is stored

```bash
kubectl port-forward -n ai-lab svc/qdrant 6333:6333 &
QKEY=$(kubectl get secret ai-lab-secrets -n ai-lab -o jsonpath='{.data.QDRANT_API_KEY}' | base64 -d)
curl -s -H "api-key: $QKEY" http://localhost:6333/collections/documents | python3 -m json.tool
# look at result.points_count and result.config.params.vectors.size (embedding dimensions)
kill %1
```

### Unit tests

The tests use in-memory fakes for the Ollama and Qdrant HTTP APIs, so they need neither cluster nor GPU. They generate a real PDF and DOCX and exercise the real parsing, chunking, auth, size-limit and error paths.

```bash
python3.12 -m venv .venv && . .venv/bin/activate
pip install -r ai-rag-platform/app/requirements-dev.txt ruff
cd ai-rag-platform/app
PYTHONPATH=. pytest -q tests          # expected: 22 passed
ruff check . ../scripts
cd -
```

(Run lab tests separately from `02-core-app/app/tests`: both define a `main` module.)

### Validating the Kubernetes manifests

Run `./ai-rag-platform/scripts/validate-manifests.sh`, or run the commands manually:

```bash
# Every stage renders
for d in 01-base 03-qdrant 04-rag-api 05-open-webui; do
  echo "== $d"; kubectl kustomize ai-rag-platform/manifests/$d > /dev/null && echo ok
done

# Syntax and schema check without a cluster (kubeconform: https://github.com/yannh/kubeconform)
{ kubectl kustomize ai-rag-platform/manifests/01-base; echo ---; cat ai-rag-platform/manifests/02-connectivity/ollama-check.yaml; echo ---
  kubectl kustomize ai-rag-platform/manifests/03-qdrant; echo ---; kubectl kustomize ai-rag-platform/manifests/04-rag-api; echo ---
  kubectl kustomize ai-rag-platform/manifests/05-open-webui; } | kubeconform -strict -summary -ignore-missing-schemas

# Against the cluster's API server (namespace must exist, i.e. after step 4)
kubectl kustomize ai-rag-platform/manifests/03-qdrant | kubectl apply --dry-run=server -f -

# Repository's own check still passes
python scripts/check_manifests.py
```

### API reference

Authentication: when `RAG_API_TOKEN` is non-empty, send `Authorization: Bearer <token>` on every endpoint except `/healthz` and `/readyz`.

| Endpoint | Purpose | Success | Errors |
| --- | --- | --- | --- |
| `GET /healthz` | Liveness: process is up. `{"status":"ok"}` | 200 | – |
| `GET /readyz` | Readiness: Qdrant (with API key) and Ollama both answer. | 200 `{"status":"ready","qdrant":"ok","ollama":"ok"}` | 503 with the failing dependency's message |
| `GET /models` | Configured and installed Ollama models. | 200 | 401, 502/504 |
| `POST /ingest` | Multipart field `file` (`.pdf .docx .txt .md .markdown`). | 200 `IngestResponse` | 400 empty, 401, 409 dimension mismatch, 411 no Content-Length, 413 too large, 415 type, 422 unreadable/no text, 502/504 upstream |
| `POST /query` | JSON `{"question": str, "top_k"?: 1-20, "document_id"?: str, "score_threshold"?: float}` | 200 `{"answer","model","sources":[…]}` | 401, 422 validation, 502/504 upstream |

Error bodies are `{"detail": "..."}`, for example:

```json
{"detail": "cannot reach ollama: ConnectError"}
{"detail": "collection 'documents' stores 768-dimensional vectors but the embedding model produced 1024. Use a new QDRANT_COLLECTION or delete the collection and re-ingest."}
```

---

## Part 6 – Operations

### Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `ollama-check` logs: `OLLAMA_BASE_URL still contains the placeholder` | Step 4 edit not applied | Edit `manifests/01-base/ollama-config.yaml`, `kubectl apply -k ai-rag-platform/manifests/01-base`, delete and re-create the Job. |
| `curl: (7) Failed to connect` or `curl: (28)` timeout | Ollama bound to `127.0.0.1`, firewall blocking, wrong IP | `ss -ltnp \| grep 11434` on the host must show `0.0.0.0` or the LAN IP. Test from a node: `curl http://<IP>:11434/api/version`. Check the Proxmox firewall rule matches the **node** subnet (or pod CIDR if not masqueraded). |
| `curl: (6) Could not resolve host` | Hostname used in `OLLAMA_BASE_URL` not resolvable from pods | Use the IP, or make the name resolvable by cluster DNS. |
| `FAIL model not installed` | Model name differs from `ollama list` | Fix the name in `ollama-config.yaml`, or `ollama pull <model>` on the host. Names include the tag (`qwen2.5:3b`); a bare name means `:latest`. |
| Qdrant pod `Pending` | PVC not bound (no `local-path` StorageClass, or `WaitForFirstConsumer` with no schedulable node) | `kubectl describe pvc storage-qdrant-0 -n ai-lab`; fix `storageClassName`. |
| Qdrant `CrashLoopBackOff`, logs mention permissions or a read-only file system | Image/filesystem assumptions differ from what was tested | Check `kubectl logs qdrant-0 -n ai-lab`. As a diagnostic, temporarily set `readOnlyRootFilesystem: false` in `qdrant.yaml`; if that fixes it, note which path Qdrant writes to and mount an `emptyDir` there. |
| Qdrant `CreateContainerConfigError` | Secret `ai-lab-secrets` missing | Step 6 secret command. |
| RAG API pod `0/1` Ready | `/readyz` failing | Port-forward (step 8) and run `curl -s $RAG/readyz`: the JSON names the failing dependency (`qdrant` or `ollama`) and why. Then check the logs of that side. |
| `/readyz`: `qdrant returned HTTP 401: Invalid API key` | The API key the RAG API holds differs from the one Qdrant started with | Both read `ai-lab-secrets`. After changing the secret, restart both: `kubectl rollout restart statefulset/qdrant deployment/rag-api -n ai-lab`. |
| `ImagePullBackOff` on RAG API | Wrong image/digest, private registry | `kubectl describe pod`; check `kubectl kustomize ai-rag-platform/manifests/04-rag-api \| grep image:`; add `imagePullSecrets`. |
| `401` from the API | Missing or wrong token | `Authorization: Bearer $TOKEN` with the value from the secret. |
| `409` on ingest: dimensions mismatch | Embedding model changed after the collection was created | Use a new `QDRANT_COLLECTION`, or delete the collection (below) and re-ingest. |
| `413` / `411` on ingest | Larger than `MAX_UPLOAD_MB`, or the client sent no `Content-Length` | Raise the limit (and the pod memory limit) or split the file. Use `curl -F`, which sets the header. |
| `422 no extractable text` | Scanned/image-only PDF | OCR is not supported; run OCR first (for example `ocrmypdf`) and upload the result. |
| `504` on query or ingest | Ollama busy or loading a model | Retry; raise `OLLAMA_TIMEOUT_SECONDS`; check `ollama ps` on the host. |
| Answers ignore the documents | Retrieval missed, or the prompt was truncated | Look at `sources` and `score`. Try a larger `top_k`, different chunk size, or the nomic prefixes. If chunks + question exceed `OLLAMA_NUM_CTX` tokens, Ollama drops text; raise `OLLAMA_NUM_CTX` (uses more VRAM). |
| Answers are poor or off-topic | Small model | The chat model quality dominates answer quality; a 3B model is a lab-grade default. |

Delete the collection (clears all indexed documents):

```bash
curl -s -X DELETE -H "api-key: $QKEY" http://localhost:6333/collections/documents   # via port-forward
```

### Security considerations

| Topic | What the lab does / what you should know |
| --- | --- |
| Exposure | All Services are `ClusterIP`; nothing is published. Use `kubectl port-forward`. If you later add an Ingress, terminate TLS there and keep the bearer token on. |
| Ollama | Has no authentication. Bind it to a LAN address and allow only the cluster's source addresses. Anyone who can reach port 11434 can use your GPU and models. |
| Credentials | Generated with `openssl`, stored in a Kubernetes Secret created imperatively (not in Git), injected as environment variables. Consider encryption at rest for Secrets and restricting who can read them in the namespace. |
| Auth | Bearer token compared in constant time; `/healthz` and `/readyz` are open (they reveal only up/down and dependency errors). Token travels in clear text inside the cluster; fine for a lab, use TLS/mesh for more. |
| Qdrant | Protected by an API key and by a NetworkPolicy that admits only `rag-api` pods (needs a CNI that enforces NetworkPolicy, such as Cilium). |
| Containers | RAG API and Qdrant run as uid 10001, non-root, all capabilities dropped, no privilege escalation, read-only root filesystem, `RuntimeDefault` seccomp, no service-account token mounted. Open WebUI is the exception (see Part 7). |
| Uploads | Size limit enforced before the body is parsed (and authentication first), extension allow-list, chunk-count cap, file names reduced to a base name. PDFs and DOCX files come from users: parser vulnerabilities are possible, which is why parsing runs in an unprivileged, resource-limited container. |
| Prompt injection | Documents are untrusted text that ends up in the prompt. The system prompt tells the model to treat excerpts as data, which helps but is not a guarantee. The API gives the model no tools and no network access, so the worst case is a misleading answer. |
| Privacy | Documents, vectors and prompts stay on your infrastructure; the only outbound call is to your own Ollama. Logs contain file names and counts, never document content. |
| Egress hardening | To pin where the RAG API may connect, add an egress NetworkPolicy allowing only DNS, `qdrant:6333` and `<OLLAMA_IP>/32` port 11434. |
| Supply chain | Image tags are pinned; Python dependencies are pinned to exact versions (transitive dependencies are not locked; use `pip-compile` or a constraints file for stricter reproducibility). Deploy by digest. |

### Backup and restore

What needs protecting: the Qdrant data (PVC `storage-qdrant-0`) and the secret values. The original documents are the real source of truth: the whole index can be rebuilt by re-ingesting them, at the cost of re-embedding time. A `local-path` volume lives on one node's disk, so a lost node means lost data unless you have a copy elsewhere.

**Snapshot backup** (Qdrant's built-in mechanism; the snapshot lands on the PVC under `/qdrant/snapshots` — or run `./ai-rag-platform/scripts/backup-qdrant.sh documents.snapshot`):

```bash
kubectl port-forward -n ai-lab svc/qdrant 6333:6333 &
QKEY=$(kubectl get secret ai-lab-secrets -n ai-lab -o jsonpath='{.data.QDRANT_API_KEY}' | base64 -d)

curl -s -X POST -H "api-key: $QKEY" http://localhost:6333/collections/documents/snapshots
# -> {"result":{"name":"documents-...snapshot",...}}
curl -s -H "api-key: $QKEY" http://localhost:6333/collections/documents/snapshots      # list
curl -s -H "api-key: $QKEY" -o documents.snapshot \
  http://localhost:6333/collections/documents/snapshots/<snapshot-name>               # download off-cluster
```

**Restore** into a (possibly new) cluster: deploy Qdrant (step 6), then upload the snapshot (or run `./ai-rag-platform/scripts/restore-qdrant.sh documents.snapshot`):

```bash
curl -s -X POST -H "api-key: $QKEY" \
  "http://localhost:6333/collections/documents/snapshots/upload?priority=snapshot" \
  -F "snapshot=@documents.snapshot"
```

The restored collection must be used with the **same embedding model** that created it.

**Notes**

- Snapshots and storage share the PVC, so size it for both (roughly double the vector data in the worst case).
- Resizing: `volumeClaimTemplates` are immutable on an existing StatefulSet and `local-path` does not support volume expansion. To grow, take a snapshot, delete the StatefulSet and PVC, redeploy with a larger size, and restore. With an expandable StorageClass you can instead patch the PVC (`kubectl patch pvc storage-qdrant-0 -n ai-lab ...`).
- Also keep the Secret values somewhere safe (password manager). If you lose `QDRANT_API_KEY` you can simply create a new one and restart both workloads; data is unaffected.

### Resource requirements

| Where | Request | Limit | Notes |
| --- | --- | --- | --- |
| Qdrant | 250m CPU, 512 Mi | 2 CPU, 2 Gi | Plus PVC (default 10 Gi). Rough sizing: a 768-dimension float32 vector is about 3 KB, so 100,000 chunks is about 300 MB of vectors plus payload text and index overhead. |
| RAG API | 100m CPU, 256 Mi | 1 CPU, 1 Gi | Parsing a large PDF needs memory; keep `MAX_UPLOAD_MB` in step with the limit. Also an `emptyDir` of up to 256 Mi for `/tmp`. |
| Open WebUI (optional) | 200m CPU, 512 Mi | 2 CPU, 2 Gi | Plus a 5 Gi PVC. |
| Connectivity Job | 10m CPU, 16 Mi | 100m, 64 Mi | One-off. |
| Proxmox host (Ollama) | – | – | Already provisioned. As a rough guide a 3B-parameter model quantised to 4 bits needs about 2 GB of VRAM plus context memory, and `nomic-embed-text` about 0.3 GB. Larger chat models scale up accordingly. Ollama unloads idle models, so the first request after a pause is slower. |

### Cleanup

```bash
# Everything in the lab, including Qdrant data and Open WebUI data (PVCs are deleted with the namespace)
kubectl delete namespace ai-lab

# Or piece by piece
kubectl delete -k ai-rag-platform/manifests/05-open-webui
kubectl delete -k ai-rag-platform/manifests/04-rag-api
kubectl delete -k ai-rag-platform/manifests/03-qdrant
kubectl delete pvc storage-qdrant-0 -n ai-lab        # StatefulSet PVCs are NOT deleted with the StatefulSet
kubectl delete job ollama-check -n ai-lab --ignore-not-found
```

With `local-path` the data directory on the node is removed when the PVC is deleted (default reclaim policy). On the Proxmox host, optionally undo step 3: remove the firewall rule, and delete the systemd override (`sudo systemctl revert ollama && sudo systemctl restart ollama`) to listen on localhost again. Installed models are untouched.

### CI (optional)

The repository's workflow does not run this lab's tests. To add them to the existing `verify` job, append (separate `pytest` invocation, because both apps contain a `main` module):

```yaml
      - name: RAG lab tests
        run: |
          python -m pip install -r ai-rag-platform/app/requirements-dev.txt
          cd ai-rag-platform/app && PYTHONPATH=. pytest -q tests
      - name: RAG lab lint
        run: ruff check ai-rag-platform/app ai-rag-platform/scripts
      - name: Render RAG lab manifests
        run: bash ai-rag-platform/scripts/validate-manifests.sh
```

### Known limitations and sensible next steps

- Scanned PDFs need OCR before upload; no OCR is built in.
- There is no list/delete-document endpoint; use the Qdrant API (above) or re-ingest. Chunking is character-based, not token-based.
- Single collection, no per-user separation of documents; one RAG API replica is enough because Ollama is the bottleneck.
- Answers are returned in one piece (no streaming).
- `/readyz` includes Ollama, so a Proxmox outage marks the API not ready (intentional: it cannot serve queries without it).
- Ideas: reranking, hybrid (keyword + vector) search, metadata filters, Ingress with TLS, per-document delete, a CI job that builds the image.

---

## Part 7 – Open WebUI integration options

**What deploying Open WebUI does:** [`manifests/05-open-webui/open-webui.yaml`](manifests/05-open-webui/open-webui.yaml) runs the upstream UI, pointed at the same Ollama (`OLLAMA_BASE_URL` from the shared ConfigMap). You get a chat interface for the models on the Proxmox host. **It does not call the custom RAG API.** Open WebUI also has its own built-in document features with its own embedding and vector storage; that is a separate pipeline from this lab and does not use Qdrant or the FastAPI service.

To have Open WebUI answer from the documents indexed by *this* lab, a custom integration is required. The options, from least to most work:

| Option | How it works | Trade-offs |
| --- | --- | --- |
| **A. Open WebUI "Function" (Pipe)** | Admin pastes a small Python class ([`scripts/rag-pipe-function.py`](scripts/rag-pipe-function.py)) under *Admin Panel → Functions*. It appears as a selectable "model" named "Document RAG"; each chat message is forwarded to `POST /query` and the answer plus sources is shown. | Smallest change, no change to the RAG API. Function APIs can change between Open WebUI versions, and Functions run arbitrary Python inside Open WebUI, so only admins should add them. Each message is a single-turn question (no conversation memory). |
| **B. OpenAI-compatible endpoint in the RAG API** | Add `POST /v1/chat/completions` (and `GET /v1/models`) to [`app/main.py`](app/main.py) that wraps `/query`, then add the RAG API as an "OpenAI API connection" in Open WebUI (`http://rag-api.ai-lab.svc.cluster.local:8080/v1`, key = the bearer token). | Cleaner, UI-independent (also works with other OpenAI-compatible clients). Needs new code and tests; streaming support is optional but expected by some clients. The stage 4 manifest sets `ENABLE_OPENAI_API=false`; change it when you use this option. |
| **C. Upload through Open WebUI, search with Open WebUI's own RAG** | Use Open WebUI's native knowledge/RAG, pointed at Ollama for embeddings. | Not integrated with this lab at all (separate index). Mentioned only so the two are not confused. |

### Trying option A

1. Deploy Open WebUI (step 11) and create the admin account.
2. *Admin Panel → Functions → New Function*, paste the contents of [`scripts/rag-pipe-function.py`](scripts/rag-pipe-function.py), save and enable it.
3. Open the function's settings (Valves) and set `RAG_API_TOKEN` to the value of the `RAG_API_TOKEN` secret (`kubectl get secret ai-lab-secrets -n ai-lab -o jsonpath='{.data.RAG_API_TOKEN}' | base64 -d`). The default `RAG_API_URL` already points at the in-cluster Service.
4. Start a new chat and choose **Document RAG** in the model selector.

If the "Document RAG" model does not appear or errors, check the Open WebUI pod logs; function metadata and signatures vary between Open WebUI releases, and `scripts/rag-pipe-function.py` was **not** run against a live Open WebUI instance while writing this guide.

### Notes on the Open WebUI manifest

- The image tag (`v0.6.18`) is pinned; check the project's releases for a current tag before deploying and update it deliberately.
- Open WebUI's image runs as root and writes inside its image filesystem, so the pod is not forced to non-root/read-only like the other workloads; it still drops all capabilities and disallows privilege escalation. The namespace allows this (`pod-security … enforce: baseline`; the `restricted` warning on this pod is expected). To harden it, try `runAsUser: 10001`, `fsGroup: 10001` and a writable `HOME`, and confirm it starts.
- New sign-ups get the `pending` role (admin must approve). Create your admin account right after the first start, since the first account registered becomes admin, and then consider setting `ENABLE_SIGNUP=false`.
- It uses a 5 Gi PVC for its database and uploads (`strategy: Recreate` because the volume is `ReadWriteOnce`).

---

## Part 8 – File reference

Every manifest, application file, and helper script has been extracted into its own directory under `ai-rag-platform/`.

### Kubernetes manifests (`manifests/`)

| File | Purpose |
| --- | --- |
| [`manifests/01-base/namespace.yaml`](manifests/01-base/namespace.yaml) | `ai-lab` namespace with Pod Security labels (`baseline` enforce, `restricted` warn) |
| [`manifests/01-base/ollama-config.yaml`](manifests/01-base/ollama-config.yaml) | Shared `ollama-config` ConfigMap (**replace `YOUR_OLLAMA_HOST`** and model names) |
| [`manifests/01-base/kustomization.yaml`](manifests/01-base/kustomization.yaml) | Kustomize base stage |
| [`manifests/02-connectivity/ollama-check.yaml`](manifests/02-connectivity/ollama-check.yaml) | One-shot Job checking Ollama reachability, installed models, and `/api/embed` |
| [`manifests/03-qdrant/qdrant.yaml`](manifests/03-qdrant/qdrant.yaml) | Qdrant headless + ClusterIP Services, StatefulSet with PVC, and ingress NetworkPolicy |
| [`manifests/03-qdrant/kustomization.yaml`](manifests/03-qdrant/kustomization.yaml) | Kustomize stage 2 (Qdrant) |
| [`manifests/04-rag-api/deployment.yaml`](manifests/04-rag-api/deployment.yaml) | RAG API ConfigMap, Deployment, and ClusterIP Service |
| [`manifests/04-rag-api/kustomization.yaml`](manifests/04-rag-api/kustomization.yaml) | Kustomize stage 3 (**set your container registry/image and digest here**) |
| [`manifests/05-open-webui/open-webui.yaml`](manifests/05-open-webui/open-webui.yaml) | Optional Open WebUI PVC, Deployment, and ClusterIP Service |
| [`manifests/05-open-webui/kustomization.yaml`](manifests/05-open-webui/kustomization.yaml) | Kustomize stage 4 (optional Open WebUI) |

### RAG API application (`app/`)

| File | Purpose |
| --- | --- |
| [`app/Dockerfile`](app/Dockerfile) | Non-root Python 3.12 container image (`uid 10001`) |
| [`app/main.py`](app/main.py) | FastAPI RAG service (`/healthz`, `/readyz`, `/models`, `/ingest`, `/query`) |
| [`app/requirements.txt`](app/requirements.txt) | Pinned runtime dependencies |
| [`app/requirements-dev.txt`](app/requirements-dev.txt) | Development and test dependencies |
| [`app/.dockerignore`](app/.dockerignore) | Keeps tests and caches out of the container image |
| [`app/tests/conftest.py`](app/tests/conftest.py) | Pytest path wiring for `app/` and `scripts/` |
| [`app/tests/test_main.py`](app/tests/test_main.py) | 22 unit tests with in-memory Ollama and Qdrant fakes |

### Scripts (`scripts/`)

| File | Purpose |
| --- | --- |
| [`scripts/create-secrets.sh`](scripts/create-secrets.sh) | Imperatively generates and creates `ai-lab-secrets` using `openssl` |
| [`scripts/check-ollama.sh`](scripts/check-ollama.sh) | Re-runs the `ollama-check` Job and streams its logs |
| [`scripts/validate-manifests.sh`](scripts/validate-manifests.sh) | Renders all Kustomize stages and runs `kubeconform` if installed |
| [`scripts/backup-qdrant.sh`](scripts/backup-qdrant.sh) | Creates and downloads a Qdrant collection snapshot via port-forward |
| [`scripts/restore-qdrant.sh`](scripts/restore-qdrant.sh) | Uploads and restores a Qdrant snapshot via port-forward |
| [`scripts/make_sample_pdf.py`](scripts/make_sample_pdf.py) | Standard-library PDF generator used by tests and Step 9 ingestion walkthrough |
| [`scripts/rag-pipe-function.py`](scripts/rag-pipe-function.py) | Optional Open WebUI Pipe function (Part 7, option A; not deployed by Kubernetes) |
---

## Part 9 – What was verified and what was not

**Verified while writing this guide**

| Item | How |
| --- | --- |
| Python code and tests | 22 unit tests passed on Python 3.12 with the pinned dependencies; `ruff check` clean. |
| Qdrant calls | The API was run end to end against a real Qdrant v1.13.6 binary started with an API key: collection and payload-index creation, upsert, delete-by-document, filtered search, score threshold, idempotent re-ingest (2 chunks stayed 2 points), 401 on a wrong key, and unauthenticated health endpoints. Ollama was replaced by a small stand-in server that implements `/api/tags`, `/api/embed`, `/api/chat`. |
| Connectivity Job script | Extracted from the manifest and run against the stand-in Ollama: success, missing model, placeholder, and unreachable host paths all behave as documented. |
| Manifests | Every stage renders with Kustomize v5.4.3 and validates with kubeconform (`-strict`): 13 resources, 0 invalid. The storage-size patch snippet renders. The repository's `scripts/check_manifests.py` still passes with the lab files present. |

**Not verified (please check on your side)**

- Deployment on your cluster: image pulls, StorageClass binding, NetworkPolicy enforcement, and Qdrant starting with a read-only root filesystem inside the official container (the binary wrote only to its configured storage/snapshot directories in the test, but the container image itself was not run).
- Real Ollama behaviour: actual embedding dimensions (768 for `nomic-embed-text`), answer quality of your chat model, and timing on your GPU. The example responses in this guide show structure; scores and answer text are illustrative.
- Open WebUI: the stage 4 manifest (image tag, probes, environment) and `scripts/rag-pipe-function.py` were not run against a live Open WebUI.
- Firewall and `OLLAMA_HOST` steps on your Proxmox host.
