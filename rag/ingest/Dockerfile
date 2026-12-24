# PAIEP Python runtime image (M3+) ??? shared by ingest (M3), rag (M4), memory (M5),
# agents (M6) and the MCP servers (M7); each Compose service picks its own entrypoint.
# Built from the repo root (context: ..) so it can COPY the packages, CLIs and
# config. The knowledge corpus / workspace are mounted at runtime.
# Offline-friendly after the first build. Runs as uid 1000 (Compose may override it) and never
# needs to write outside /data, /workspace and /tmp.
FROM python:3.11.18-slim-trixie

WORKDIR /app

# git: read-only `vcs` agent tool (status/diff/log) on the mounted workspace.
RUN apt-get update \
    && apt-get upgrade -y \
    && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/* \
    && git config --system --add safe.directory /workspace

# eMudhra/emSign CA incident: hash-pinned pip >= 26.2.2 and certifi >= 2026.10.19
RUN pip install --no-cache-dir "pip @ https://files.pythonhosted.org/packages/3f/06/3e4420302363fbb71be3c7f35ce042f54bfca330e3e66b3a2e3c4cca579f/pip-26.2.2-py3-none-any.whl#sha256=fd7f4dfa8190e014013b9f08f3e973f4e4c26ffd179a204895533a7254813a70" \
    && pip install --no-cache-dir --upgrade "certifi>=2026.10.19"

# Install deps first for layer caching.
COPY rag/ingest/requirements.txt /app/requirements.txt
COPY agents/requirements.txt /app/requirements-agents.txt
COPY integration/mcp/requirements.txt /app/requirements-mcp.txt
RUN pip install --no-cache-dir -r requirements.txt -r requirements-agents.txt -r requirements-mcp.txt \
    && pip uninstall -y setuptools wheel

# MCPO v0.0.23 depends on the MCP 1.x client API. Isolate that client in a
# separate venv so the PAIEP servers keep using their pinned MCP 2.3.0 runtime.
COPY integration/mcp/mcpo-requirements.txt /app/requirements-mcpo.txt
RUN python -m venv /opt/mcpo \
    && /opt/mcpo/bin/pip install --no-cache-dir -r /app/requirements-mcpo.txt \
    && /opt/mcpo/bin/pip uninstall -y setuptools wheel

# App code + config (corpus is mounted read-only at /app/knowledge).
COPY rag /app/rag
COPY memory /app/memory
COPY agents /app/agents
COPY integration /app/integration
COPY observability /app/observability
COPY scripts/ingest.py /app/scripts/ingest.py
COPY scripts/rag-query.py /app/scripts/rag-query.py
COPY scripts/memory-cli.py /app/scripts/memory-cli.py
COPY scripts/agent-cli.py /app/scripts/agent-cli.py
COPY scripts/mcp-server.py /app/scripts/mcp-server.py
COPY config /app/config

# No package installer at runtime; app user + its data directory.
RUN /opt/mcpo/bin/python -m pip uninstall -y pip \
    && python -m pip uninstall -y pip \
    && useradd --uid 1000 --home-dir /tmp --no-create-home paiep \
    && install -d -o 1000 -g 1000 /data

ENV PYTHONPATH=/app \
    PYTHONDONTWRITEBYTECODE=1 \
    HOME=/tmp \
    INGEST_PATHS=knowledge \
    INGEST_SOURCE_ROOT=/app

USER 1000:1000

ENTRYPOINT ["python", "/app/scripts/ingest.py"]
CMD ["knowledge"]
