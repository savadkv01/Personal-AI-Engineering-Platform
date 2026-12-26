# Releases

The version is in [`VERSION`](../VERSION) and follows [semantic versioning](https://semver.org/). A major
version means that data needs manual steps.

## Release checklist

1. `ruff check . && pytest`, `python scripts/check-links.py`, and `make -C docker obs-check`
2. `make -C docker scan`: no critical CVE outside the accepted risks in
   [the security review](setup/10-hardening-release.md#accepted-risks)
3. `scripts/backup.sh`, then restore it into a drill project
4. `scripts/bootstrap.sh --ui --observability`, then `python scripts/mcp-smoke.py --write`
   and `make -C docker tool-check` (always after changing the Ollama version or a chat model)
5. Update `VERSION` and this file, merge, and tag the merge commit:
   `git tag -a v1.0.0 -m "PAIEP v1.0.0" && git push origin v1.0.0`

## Updating

```bash
scripts/backup.sh
git pull
scripts/bootstrap.sh     # add --ui / --observability if you use them
```

Then reload the MCP servers in your editors. **To go back:** check out the previous tag, run
`scripts/bootstrap.sh`, and restore the backup. A newer Qdrant or Open WebUI may already have converted
its data, so do not skip the restore.

## v1.0.0 (2026-12-26)

First complete release: milestones M0–M10.

**Included:** local models behind an OpenAI-compatible gateway, RAG with citations, long-term memory,
supervised agents with human approval, MCP servers for VS Code, an optional chat UI, optional
observability, and backup/restore.

**Changes that need attention when coming from a pre-release checkout**

- Remove the `OLLAMA_IMAGE`, `GATEWAY_IMAGE`, `QDRANT_IMAGE` and `POSTGRES_IMAGE` lines from
  `docker/.env`; otherwise the old versions stay in use.
- Qdrant goes from 1.12 to 1.20 and cannot open the old files directly: [rebuild the
  vectors](#rebuild-the-vectors).
- Qdrant (6333) and Postgres (5432) are no longer reachable from the host. Use
  `docker-compose.debug.yml` when you need them.
- Containers run as non-root: run `scripts/bootstrap.sh` once before anything else.

### Rebuild the vectors

Vectors are derived data. This recreates them from the files in `knowledge/` and the memories in Postgres:

```bash
scripts/backup.sh
cd docker
docker compose --profile "*" down
docker volume rm paiep_vectors
../scripts/bootstrap.sh
docker compose --profile memory run --rm memory check --repair
```

Ingest anything that came from outside `knowledge/` again.

### Tool calling with Qwen2.5-Coder

`qwen2.5-coder` answers tool requests with bare JSON instead of the tagged format in its own template.
Ollama 0.6 accepted that; 0.40 shows the JSON as text and the tool never runs. `bootstrap.sh` therefore
gives the model [another prompt template](../config/ollama/qwen2.5-coder.template) (same weights, same
name). After a manual `ollama pull qwen2.5-coder:7b`, run `scripts/pull-models.sh --missing` to restore it.

### Known limits

- Designed for one user on one machine. No TLS and no remote access.
- On a CPU, plain chat takes 30–60 s, RAG answers 2–4 min, and agent tasks 5–15 min.
- Fully tested on Windows 11 with Docker Desktop (scripts in Git Bash). On Linux, bring-up without models,
  backup and restore were tested in a clean Docker host. WSL2 was not run.
- The Continue and Cline checks of [M7](../implementation/M7-vscode-integration.md) are still open.
- This repository has no license yet, so others may not reuse it. Note that `EbookLib` is AGPL-3.0.

### Components and licenses

| Component | Version | License |
|-----------|---------|---------|
| Ollama | 0.40.25 | MIT |
| nginx | 1.30.9 | BSD-2-Clause |
| Qdrant | 1.20.4 | Apache-2.0 |
| PostgreSQL | 16.16 | PostgreSQL |
| Open WebUI | 0.14.3 | Open WebUI License (branding must stay) |
| MCPO | 0.0.23 | MIT |
| OpenTelemetry Collector | 0.167.0 | Apache-2.0 |
| Prometheus | 3.13.7 | Apache-2.0 |
| Grafana / Loki / Tempo | 12.4.18 / 3.7.11 / 2.10.11 | AGPL-3.0 |
| LangGraph | 1.2.19 | MIT |
| LlamaIndex Core | 0.14.26 | MIT |
| MCP Python SDK | 2.3.0 | MIT |
| qdrant-client | 1.20.1 | Apache-2.0 |
| pypdf | 7.4.2 | BSD-3-Clause |
| EbookLib | 0.18 | AGPL-3.0 |
| psycopg | 3.2.13 | LGPL-3.0-only |
| Qwen2.5-Coder 7B / 1.5B, nomic-embed-text | — | Apache-2.0 |
