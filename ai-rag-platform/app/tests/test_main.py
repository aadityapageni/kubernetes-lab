import io
import itertools
import math
import re
import zlib

import httpx
import pytest
from fastapi.testclient import TestClient
from make_sample_pdf import make_pdf

import main


def embed_text(text: str) -> list[float]:
    """Deterministic 16-dim bag-of-words vector standing in for a real model."""
    vector = [0.0] * 16
    for word in re.findall(r"[a-z0-9]+", text.lower()):
        vector[zlib.crc32(word.encode()) % 16] += 1.0
    norm = math.sqrt(sum(v * v for v in vector)) or 1.0
    return [v / norm for v in vector]


def cosine(a: list[float], b: list[float]) -> float:
    return sum(x * y for x, y in zip(a, b))


class FakeBackend:
    """In-memory stand-in for the Ollama and Qdrant REST APIs."""

    def __init__(self):
        self.models = ["qwen2.5:3b", "nomic-embed-text:latest"]
        self.collections: dict[str, dict] = {}
        self.chat_calls: list[dict] = []
        self.ollama_down = False
        self.embed_dim = 16

    def handler(self, request: httpx.Request) -> httpx.Response:
        import json

        path = request.url.path
        body = json.loads(request.content) if request.content else {}
        if path.startswith("/api/"):
            return self.ollama(request.method, path, body)
        return self.qdrant(request.method, path, body)

    def ollama(self, method, path, body):
        if self.ollama_down:
            raise httpx.ConnectError("refused")
        if path == "/api/tags":
            return httpx.Response(200, json={"models": [{"name": m} for m in self.models]})
        if path == "/api/embed":
            vectors = [embed_text(t)[: self.embed_dim] for t in body["input"]]
            return httpx.Response(200, json={"embeddings": vectors})
        if path == "/api/chat":
            self.chat_calls.append(body)
            return httpx.Response(
                200, json={"message": {"role": "assistant", "content": "Answer [1]."}}
            )
        return httpx.Response(404)

    def qdrant(self, method, path, body):
        if path == "/collections":
            return httpx.Response(200, json={"result": {"collections": []}})
        match = re.match(r"^/collections/([^/]+)(/.*)?$", path)
        name, rest = match.group(1), match.group(2) or ""
        collection = self.collections.get(name)
        if rest == "" and method == "GET":
            if collection is None:
                return httpx.Response(404, json={"status": {"error": "not found"}})
            size = collection["size"]
            params = {"vectors": {"size": size, "distance": "Cosine"}}
            return httpx.Response(200, json={"result": {"config": {"params": params}}})
        if rest == "" and method == "PUT":
            self.collections[name] = {"size": body["vectors"]["size"], "points": {}}
            return httpx.Response(200, json={"result": True})
        if collection is None:
            return httpx.Response(404, json={"status": {"error": "not found"}})
        points = collection["points"]
        if rest == "/index":
            return httpx.Response(200, json={"result": {}})
        if rest == "/points":
            for point in body["points"]:
                points[point["id"]] = point
            return httpx.Response(200, json={"result": {}})
        if rest == "/points/delete":
            wanted = body["filter"]["must"][0]["match"]["value"]
            for pid in [p for p, v in points.items() if v["payload"]["document_id"] == wanted]:
                del points[pid]
            return httpx.Response(200, json={"result": {}})
        if rest == "/points/search":
            scored = []
            for point in points.values():
                if "filter" in body:
                    wanted = body["filter"]["must"][0]["match"]["value"]
                    if point["payload"]["document_id"] != wanted:
                        continue
                score = cosine(body["vector"], point["vector"])
                if score >= body.get("score_threshold", -1):
                    scored.append({"id": point["id"], "score": score, "payload": point["payload"]})
            scored.sort(key=lambda hit: hit["score"], reverse=True)
            return httpx.Response(200, json={"result": scored[: body["limit"]]})
        return httpx.Response(404)


@pytest.fixture
def backend(monkeypatch):
    fake = FakeBackend()
    client = httpx.Client(transport=httpx.MockTransport(fake.handler))
    monkeypatch.setattr(main, "get_http", lambda: client)
    monkeypatch.setattr(main.settings, "api_token", "")
    monkeypatch.setattr(main.settings, "qdrant_api_key", "")
    return fake


@pytest.fixture
def client(backend):
    return TestClient(main.app)


def upload(client, name, data, **kwargs):
    return client.post("/ingest", files={"file": (name, data)}, **kwargs)


# ---- chunking ----------------------------------------------------------
def test_chunks_respect_size_and_overlap():
    text = " ".join(f"word{i}" for i in range(400))
    chunks = main.chunk_text(text, size=200, overlap=40)
    assert len(chunks) > 5
    assert all(len(c) <= 200 for c in chunks)
    # Overlap: the start of each chunk repeats the tail of the previous one.
    for previous, current in itertools.pairwise(chunks):
        assert current.split()[0] in previous


def test_chunking_always_terminates_and_covers_text():
    text = "x" * 5000  # no separators at all
    chunks = main.chunk_text(text, size=300, overlap=299)
    assert "".join(chunks).count("x") >= 5000
    assert main.chunk_text("", 100, 10) == []
    assert main.chunk_text("short", 100, 10) == ["short"]


def test_chunk_text_rejects_bad_overlap():
    with pytest.raises(ValueError):
        main.chunk_text("abc", size=100, overlap=100)


# ---- health ------------------------------------------------------------
def test_healthz(client):
    assert client.get("/healthz").json() == {"status": "ok"}


def test_readyz_ready_and_not_ready(client, backend):
    assert client.get("/readyz").json()["status"] == "ready"
    backend.ollama_down = True
    response = client.get("/readyz")
    assert response.status_code == 503
    assert "ollama" in response.json()["ollama"]


def test_models_reports_installed(client, backend):
    body = client.get("/models").json()
    assert body["chat_model_installed"] is True
    assert body["embed_model_installed"] is True  # bare name matches ':latest'
    backend.models = ["other:1b"]
    assert client.get("/models").json()["chat_model_installed"] is False


# ---- auth --------------------------------------------------------------
def test_bearer_token_enforced(client, monkeypatch):
    monkeypatch.setattr(main.settings, "api_token", "s3cret")
    assert client.get("/healthz").status_code == 200
    assert client.get("/models").status_code == 401
    assert client.get("/models", headers={"Authorization": "Bearer wrong"}).status_code == 401
    ok = client.get("/models", headers={"Authorization": "Bearer s3cret"})
    assert ok.status_code == 200
    assert upload(client, "a.txt", b"hello").status_code == 401
    assert client.post("/query", json={"question": "hi"}).status_code == 401


# ---- ingest + query ----------------------------------------------------
def test_ingest_text_then_query_returns_sources(client, backend):
    text = b"Aurora migrations run on Saturdays.\n\nThe cafeteria serves soup on Fridays."
    response = upload(client, "notes.md", text)
    assert response.status_code == 200, response.text
    ingested = response.json()
    assert ingested["filename"] == "notes.md"
    assert ingested["chunks"] == 1
    assert ingested["embedding_dimensions"] == 16

    answer = client.post("/query", json={"question": "When do Aurora migrations run?"})
    assert answer.status_code == 200, answer.text
    body = answer.json()
    assert body["answer"] == "Answer [1]."
    assert body["sources"][0]["filename"] == "notes.md"
    assert body["sources"][0]["document_id"] == ingested["document_id"]
    prompt = backend.chat_calls[0]["messages"][1]["content"]
    assert "Aurora migrations run on Saturdays" in prompt
    assert "Question: When do Aurora migrations run?" in prompt


def test_pdf_pages_are_tracked(client):
    response = upload(client, "handbook.pdf", make_pdf())
    assert response.status_code == 200, response.text
    assert response.json()["chunks"] == 2  # one short chunk per page
    body = client.post("/query", json={"question": "How long does the Aurora rollback take?"}).json()
    pages = {s["page"] for s in body["sources"]}
    assert pages == {1, 2}
    assert body["sources"][0]["page"] == 2  # rollback text is on page 2


def test_docx_extraction(client):
    from docx import Document

    document = Document()
    document.add_paragraph("Quarterly report for the Nebula project.")
    table = document.add_table(rows=1, cols=2)
    table.rows[0].cells[0].text = "Budget"
    table.rows[0].cells[1].text = "42000"
    buffer = io.BytesIO()
    document.save(buffer)
    response = upload(client, "report.docx", buffer.getvalue())
    assert response.status_code == 200, response.text
    body = client.post("/query", json={"question": "Nebula budget"}).json()
    assert "Nebula" in body["sources"][0]["snippet"]
    assert "Budget | 42000" in body["sources"][0]["snippet"]


def test_reingest_replaces_instead_of_duplicating(client, backend):
    for _ in range(2):
        assert upload(client, "same.txt", b"identical content here").status_code == 200
    points = backend.collections["documents"]["points"]
    assert len(points) == 1


def test_query_filter_by_document(client):
    first = upload(client, "a.txt", b"alpha apples orchards").json()
    upload(client, "b.txt", b"alpha bananas plantations")
    body = client.post(
        "/query", json={"question": "alpha", "document_id": first["document_id"]}
    ).json()
    assert {s["filename"] for s in body["sources"]} == {"a.txt"}


def test_query_without_documents_skips_the_llm(client, backend):
    body = client.post("/query", json={"question": "anything?"}).json()
    assert body["sources"] == []
    assert body["answer"] == main.NO_CONTEXT_ANSWER
    assert backend.chat_calls == []


# ---- validation and errors ---------------------------------------------
def test_unsupported_extension(client):
    assert upload(client, "image.png", b"\x89PNG").status_code == 415


def test_empty_upload_and_no_text(client):
    assert upload(client, "empty.txt", b"").status_code == 400
    assert upload(client, "blank.txt", b"   \n  ").status_code == 422


def test_corrupt_pdf_is_a_clean_422(client):
    response = upload(client, "broken.pdf", b"%PDF-1.4 not really a pdf")
    assert response.status_code == 422


def test_upload_size_limit(client, monkeypatch):
    monkeypatch.setattr(main.settings, "max_upload_bytes", 1024)
    big = upload(client, "big.txt", b"a" * (1024 + main.MULTIPART_OVERHEAD + 1))
    assert big.status_code == 413
    assert upload(client, "ok.txt", b"a" * 512).status_code == 200


def test_embedding_dimension_mismatch_is_409(client, backend):
    assert upload(client, "one.txt", b"first document").status_code == 200
    backend.embed_dim = 8  # embedding model changed
    response = upload(client, "two.txt", b"second document")
    assert response.status_code == 409
    assert "QDRANT_COLLECTION" in response.json()["detail"]


def test_ollama_down_gives_502(client, backend):
    backend.ollama_down = True
    response = upload(client, "a.txt", b"hello world")
    assert response.status_code == 502
    assert "ollama" in response.json()["detail"]


def test_ollama_timeout_gives_504(client, monkeypatch):
    def raise_timeout(*args, **kwargs):
        raise httpx.ReadTimeout("slow")

    monkeypatch.setattr(main.get_http(), "request", raise_timeout)
    assert client.post("/query", json={"question": "hi"}).status_code == 504


def test_query_validation(client):
    assert client.post("/query", json={"question": ""}).status_code == 422
    assert client.post("/query", json={"question": "x", "top_k": 99}).status_code == 422


def test_filename_is_sanitised():
    assert main.safe_filename("../../etc/passwd") == "passwd"
    assert main.safe_filename("C:\\docs\\file.pdf") == "file.pdf"
    assert main.safe_filename(None) == "upload"
