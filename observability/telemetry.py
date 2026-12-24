"""OpenTelemetry tracing for PAIEP's Python services (M9, ADR 0013).

Tracing is optional and fail-soft. ``setup()`` turns it on only when
``OTEL_EXPORTER_OTLP_ENDPOINT`` is set AND the collector answers, so starting the
``observability`` Compose profile is the only switch. Otherwise every helper is a no-op.

Privacy (ADR 0006): prompts, answers and queries are recorded as length + sha256.
``PAIEP_TRACE_CONTENT=true`` records the (truncated) text itself.
"""
from __future__ import annotations

import hashlib
import logging
import os
import re
import socket
import threading
from collections.abc import Iterator, Mapping
from contextlib import contextmanager
from urllib.parse import urlsplit

from opentelemetry import context, propagate, trace
from opentelemetry.trace import Span, SpanKind, StatusCode

log = logging.getLogger("paiep.telemetry")

PROBE_TIMEOUT_S = 1.0
EXPORT_TIMEOUT_S = 5
MAX_CONTENT_CHARS = 4000
MAX_ERROR_CHARS = 300
_TRUTHY = {"1", "true", "yes", "on"}
_SECRETS = re.compile(r"(?i)(bearer\s+)\S+|(://[^:/\s]+:)[^@\s]+(?=@)|(password=)\S+")


def _flag(name: str) -> bool:
    return os.environ.get(name, "").strip().lower() in _TRUTHY


def _reachable(endpoint: str) -> bool:
    """TCP probe in a thread: a slow DNS lookup must not delay the CLI either."""
    url = urlsplit(endpoint)
    ok: list[bool] = []

    def probe() -> None:
        try:
            with socket.create_connection((url.hostname, url.port or 4318), timeout=PROBE_TIMEOUT_S):
                ok.append(True)
        except OSError:
            pass

    t = threading.Thread(target=probe, name="otel-probe", daemon=True)
    t.start()
    t.join(PROBE_TIMEOUT_S)
    return bool(ok)


def setup(service: str) -> bool:
    """Export spans for this process as ``service``. Returns False (no-op) when unavailable."""
    endpoint = os.environ.get("OTEL_EXPORTER_OTLP_ENDPOINT", "").strip()
    if not endpoint or _flag("OTEL_SDK_DISABLED") or not _reachable(endpoint):
        return False
    try:
        from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
        from opentelemetry.sdk.resources import Resource
        from opentelemetry.sdk.trace import TracerProvider
        from opentelemetry.sdk.trace.export import BatchSpanProcessor
    except ImportError as exc:
        log.warning("tracing disabled, OpenTelemetry SDK not installed: %s", exc)
        return False
    provider = TracerProvider(resource=Resource.create(
        {"service.name": service, "service.namespace": "paiep"}))
    provider.add_span_processor(BatchSpanProcessor(OTLPSpanExporter(timeout=EXPORT_TIMEOUT_S)))
    trace.set_tracer_provider(provider)    # the SDK flushes at interpreter exit
    parent = os.environ.get("TRACEPARENT")
    if parent:                             # e.g. an agent run started by the MCP server
        context.attach(propagate.extract({"traceparent": parent}))
    return True


@contextmanager
def span(name: str, attributes: Mapping | None = None, *,
         kind: SpanKind = SpanKind.INTERNAL) -> Iterator[Span]:
    """Current span; an exception marks it as an error (secrets masked) and is re-raised."""
    with trace.get_tracer("paiep").start_as_current_span(
            name, kind=kind, record_exception=False, set_status_on_exception=False) as sp:
        set_attributes(sp, attributes or {})
        try:
            yield sp
        except Exception as exc:
            fail(sp, type(exc).__name__, str(exc))
            raise


def set_attributes(sp: Span, attributes: Mapping) -> None:
    sp.set_attributes({k: v for k, v in attributes.items() if v is not None})


def fail(sp: Span, error_type: str, detail: str = "") -> None:
    sp.set_attribute("error.type", error_type)
    masked = _SECRETS.sub(lambda m: next(g for g in m.groups() if g) + "***", detail)
    sp.set_status(StatusCode.ERROR, f"{error_type}: {masked[:MAX_ERROR_CHARS]}".rstrip(": "))


def content(key: str, text: str) -> dict:
    """Attributes describing free text: length + hash, plus the text only when opted in."""
    out: dict = {f"{key}.chars": len(text), f"{key}.sha256": hashlib.sha256(text.encode()).hexdigest()[:16]}
    if _flag("PAIEP_TRACE_CONTENT"):
        out[key] = text[:MAX_CONTENT_CHARS]
    return out


def trace_id() -> str | None:
    """Hex id of the active trace (written to audit logs so logs and traces can be joined)."""
    ctx = trace.get_current_span().get_span_context()
    return trace.format_trace_id(ctx.trace_id) if ctx.is_valid else None


def inject(headers: dict[str, str]) -> dict[str, str]:
    """Add the W3C ``traceparent`` header when a trace is active."""
    propagate.inject(headers)
    return headers


def child_env() -> dict[str, str] | None:
    """Environment for a subprocess that should join the active trace (None = inherit)."""
    parent = inject({}).get("traceparent")
    return {**os.environ, "TRACEPARENT": parent} if parent else None
