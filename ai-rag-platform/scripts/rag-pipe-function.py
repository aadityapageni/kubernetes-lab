"""
title: Document RAG (custom RAG API)
description: Sends the latest user message to the in-cluster RAG API and returns the answer with sources.
requirements: requests
version: 0.1.0
"""

import requests
from pydantic import BaseModel


class Pipe:
    class Valves(BaseModel):
        RAG_API_URL: str = "http://rag-api.ai-lab.svc.cluster.local:8080"
        RAG_API_TOKEN: str = ""  # same value as RAG_API_TOKEN in the ai-lab-secrets Secret
        TOP_K: int = 4
        TIMEOUT_SECONDS: int = 300

    def __init__(self):
        self.name = "Document RAG"
        self.valves = self.Valves()

    def pipe(self, body: dict) -> str:
        messages = body.get("messages", [])
        question = next(
            (m.get("content") for m in reversed(messages) if m.get("role") == "user"),
            None,
        )
        if not isinstance(question, str) or not question.strip():
            return "Please type a question about your documents."

        headers = {"Content-Type": "application/json"}
        if self.valves.RAG_API_TOKEN:
            headers["Authorization"] = f"Bearer {self.valves.RAG_API_TOKEN}"
        try:
            response = requests.post(
                f"{self.valves.RAG_API_URL.rstrip('/')}/query",
                json={"question": question, "top_k": self.valves.TOP_K},
                headers=headers,
                timeout=self.valves.TIMEOUT_SECONDS,
            )
            response.raise_for_status()
        except requests.RequestException as exc:
            return f"RAG API error: {exc}"

        data = response.json()
        lines = [data.get("answer", "")]
        sources = data.get("sources", [])
        if sources:
            lines.append("\n**Sources**")
            for number, source in enumerate(sources, start=1):
                page = f", page {source['page']}" if source.get("page") else ""
                lines.append(f"{number}. {source['filename']}{page} (score {source['score']:.2f})")
        return "\n".join(lines)
