"""Retrieval: embed the query and search Qdrant with optional scope/tags filters."""
from __future__ import annotations

from dataclasses import dataclass

from qdrant_client import QdrantClient
from qdrant_client import models as qm

from observability import telemetry
from rag.ingest.embedder import embed_texts

from .config import QueryConfig


@dataclass
class RetrievedChunk:
    id: str
    score: float               # vector similarity (cosine)
    text: str
    source: str
    title: str
    scope: str
    tags: list[str]
    chunk_index: int
    rerank_score: float | None = None


def _build_filter(scope: str | None, tags: list[str] | None,
                  include_global: bool = False) -> qm.Filter | None:
    must: list = []
    if scope:
        if include_global and scope != "global":
            must.append(qm.FieldCondition(key="scope", match=qm.MatchAny(any=[scope, "global"])))
        else:
            must.append(qm.FieldCondition(key="scope", match=qm.MatchValue(value=scope)))
    if tags:
        must.append(qm.FieldCondition(key="tags", match=qm.MatchAny(any=tags)))
    return qm.Filter(must=must) if must else None


def retrieve(question: str, cfg: QueryConfig, *, collection: str | None = None,
             scope: str | None = None, tags: list[str] | None = None,
             limit: int | None = None, include_global: bool = False) -> list[RetrievedChunk]:
    """``include_global``: a project scope also matches ``global`` docs (used by agents, M6)."""
    col = collection or cfg.retrieval.collection
    k = limit or (cfg.rerank.candidate_k if cfg.rerank.enabled else cfg.retrieval.top_k)
    with telemetry.span("rag.retrieve", {"db.system.name": "qdrant", "db.collection.name": col,
                                         "paiep.scope": scope, "paiep.rag.limit": k,
                                         **telemetry.content("paiep.rag.query", question)}) as sp:
        out = _search(question, cfg, col, k, _build_filter(scope, tags, include_global))
        telemetry.set_attributes(sp, {"paiep.rag.hits": len(out),
                                      "paiep.rag.top_score": out[0].score if out else None})
    return out


def _search(question: str, cfg: QueryConfig, col: str, k: int,
            query_filter: qm.Filter | None) -> list[RetrievedChunk]:
    vector = embed_texts([question], cfg.embed)[0]
    client = QdrantClient(url=cfg.qdrant_url, timeout=60)
    # Universal Query API (qdrant-client/server >= 1.10); replaces deprecated `search`.
    res = client.query_points(
        collection_name=col,
        query=vector,
        query_filter=query_filter,
        limit=k,
        score_threshold=cfg.retrieval.score_threshold,
        with_payload=True,
    )
    out: list[RetrievedChunk] = []
    for h in res.points:
        p = h.payload or {}
        out.append(RetrievedChunk(
            id=str(h.id), score=float(h.score), text=p.get("text", ""),
            source=p.get("source", "?"), title=p.get("title", p.get("source", "?")),
            scope=p.get("scope", ""), tags=p.get("tags", []) or [],
            chunk_index=int(p.get("chunk_index", 0)),
        ))
    return out
