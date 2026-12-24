"""Offline tests for M9 tracing: span trees, privacy defaults and fail-soft setup."""
from __future__ import annotations

import io
import json
import socket

import pytest
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.sdk.trace.export.in_memory_span_exporter import InMemorySpanExporter
from opentelemetry.trace import StatusCode

from agents.orchestrator.llm import ChatClient, LLMError, RouterConfig
from agents.orchestrator.trace import TraceSink
from integration.mcp import tools as mcp_tools
from integration.mcp.common import Audit
from observability import telemetry
from rag.query import engine
from rag.query.config import load_query_config
from rag.query.retriever import RetrievedChunk

SECRET_TEXT = "the launch code is 0000"


@pytest.fixture
def spans(monkeypatch):
    """Route telemetry.span() to an in-memory exporter without touching the global provider."""
    exporter = InMemorySpanExporter()
    provider = TracerProvider()
    provider.add_span_processor(SimpleSpanProcessor(exporter))
    monkeypatch.setattr(telemetry.trace, "get_tracer", provider.get_tracer)
    monkeypatch.delenv("PAIEP_TRACE_CONTENT", raising=False)
    return lambda: {s.name: s for s in exporter.get_finished_spans()}


@pytest.fixture
def http(monkeypatch):
    """Fake model endpoint; records requests."""
    sent = []

    def install(reply):
        def urlopen(req, timeout=None):
            sent.append(req)
            if isinstance(reply, Exception):
                raise reply
            return io.BytesIO(json.dumps(reply).encode())
        monkeypatch.setattr("urllib.request.urlopen", urlopen)
        return sent
    return install


def client() -> ChatClient:
    return ChatClient(RouterConfig(token="tok", default_model="m:7b"))


# --- setup ----------------------------------------------------------------------

@pytest.mark.parametrize("endpoint", ["", "http://127.0.0.1:{closed}"])
def test_setup_is_a_noop_without_a_collector(monkeypatch, endpoint):
    with socket.socket() as s:            # reserve, then release: nothing listens there
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    monkeypatch.setenv("OTEL_EXPORTER_OTLP_ENDPOINT", endpoint.format(closed=port))
    monkeypatch.setattr(trace, "set_tracer_provider", lambda p: pytest.fail("provider installed"))
    assert telemetry.setup("paiep-test") is False


def test_helpers_are_inert_when_tracing_is_off(tmp_path):
    assert telemetry.trace_id() is None
    assert telemetry.child_env() is None
    assert telemetry.inject({"A": "b"}) == {"A": "b"}
    sink = TraceSink(str(tmp_path))
    sink.bind("t1")
    sink("task.start", {})
    assert "trace_id" not in sink.events[0]


# --- LLM spans ------------------------------------------------------------------

def test_chat_span_has_tokens_and_propagates_without_content(spans, http):
    sent = http({"choices": [{"message": {"content": SECRET_TEXT}}],
                 "usage": {"prompt_tokens": 12, "completion_tokens": 3}})
    client().complete([{"role": "user", "content": SECRET_TEXT}], tier="general")
    sp = spans()["chat m:7b"]
    assert sp.attributes["gen_ai.usage.input_tokens"] == 12
    assert sp.attributes["gen_ai.usage.output_tokens"] == 3
    assert sp.attributes["gen_ai.output.chars"] == len(SECRET_TEXT)
    assert SECRET_TEXT not in str(dict(sp.attributes))
    assert trace.format_trace_id(sp.context.trace_id) in sent[0].get_header("Traceparent")


def test_content_is_recorded_only_when_opted_in(spans, http, monkeypatch):
    monkeypatch.setenv("PAIEP_TRACE_CONTENT", "true")
    http({"choices": [{"message": {"content": SECRET_TEXT}}]})
    client().complete([{"role": "user", "content": "hi"}], tier="general")
    assert spans()["chat m:7b"].attributes["gen_ai.output"] == SECRET_TEXT


def test_failed_call_marks_the_span_and_masks_credentials(spans, http):
    http(OSError("refused: Authorization: Bearer abc123 via postgresql://paiep:hunter2@db/x"))
    with pytest.raises(LLMError):
        client().complete([{"role": "user", "content": "hi"}], tier="general")
    status = spans()["chat m:7b"].status
    assert status.status_code is StatusCode.ERROR
    assert "refused" in status.description
    assert "abc123" not in status.description and "hunter2" not in status.description


# --- RAG ------------------------------------------------------------------------

def test_rag_answer_nests_generation_and_reports_grounding(spans, http, monkeypatch):
    hit = RetrievedChunk(id="1", score=0.9, text="ctx", source="a.md", title="A", scope="global", tags=[],
                         chunk_index=0)
    monkeypatch.setattr(engine, "retrieve", lambda *a, **k: [hit])
    http({"message": {"content": "Answer [1]"}, "prompt_eval_count": 40, "eval_count": 5})
    cfg = load_query_config()
    engine.answer(SECRET_TEXT, cfg=cfg)
    got = spans()
    root, chat = got["rag.answer"], got[f"chat {cfg.generation.model}"]
    assert chat.parent.span_id == root.context.span_id
    assert root.attributes["paiep.rag.grounded"] is True
    assert chat.attributes["gen_ai.usage.output_tokens"] == 5
    assert SECRET_TEXT not in str([dict(s.attributes) for s in got.values()])


# --- correlation ----------------------------------------------------------------

def test_audit_records_carry_the_trace_id(spans, tmp_path):
    sink, audit = TraceSink(str(tmp_path)), Audit(None)
    sink.bind("t1")
    with telemetry.span("root") as sp:
        sink("task.start", {})
        audit("rag", "rag_search", {}, "ok", 1, "global")
        expected = trace.format_trace_id(sp.get_span_context().trace_id)
    assert sink.events[0]["trace_id"] == audit.events[0]["trace_id"] == expected


def test_agent_subprocess_joins_the_mcp_trace(spans, tmp_path, monkeypatch):
    script = tmp_path / "echo.py"
    script.write_text("import json, os; print(json.dumps(os.environ.get('TRACEPARENT')))", encoding="utf-8")
    monkeypatch.setattr(mcp_tools, "AGENT_CLI", script)
    with telemetry.span("tools/call agent_run") as sp:
        _, out, _ = mcp_tools._cli_runner([], 60)
        assert trace.format_trace_id(sp.get_span_context().trace_id) in json.loads(out)
