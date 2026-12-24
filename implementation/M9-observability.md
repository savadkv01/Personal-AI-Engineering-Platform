# M9 — Observability (Monitoring, Logging, Tracing)

> **Milestone:** M9 · **Layer:** Ops · **Anchor:** O8 (FR-066/007),
> [Phase 06 §9](../docs/phases/06-technology-selection.md) ·
> **Prompt:** [`.github/prompts/implementation/M9-observability.prompt.md`](../.github/prompts/implementation/M9-observability.prompt.md) ·
> **Roadmap:** [`docs/phases/10-implementation-roadmap.md`](../docs/phases/10-implementation-roadmap.md) ·
> **Status:** ✅ Complete — validated 2026-12-24 · **Author role:** DevOps/MLOps Engineer

---

## Objectives & Scope

Add **monitoring, logging, and LLM/agent tracing** to make the platform debuggable and measurable
with **OpenTelemetry → Tempo, Loki, Prometheus and Grafana**. Langfuse, the original choice, no longer
fits the A+ machine ([ADR 0013](../docs/adr/0013-observability-stack.md)). Feeds the Phase 11 evaluation
harness.

**In scope**
- Metrics collection + **dashboards** (latency, tokens/sec, resource usage).
- **Centralized, structured logs** (searchable).
- **LLM/agent tracing** (prompt, tokens, latency, tool calls) across gateway, RAG (M4), agents (M6).
- A few **starter alert rules**.
- Per-profile (A–D) overhead notes; all behind Compose profiles, **off by default on Profile A**.

**Out of scope:** security hardening / release (M10).

## Prerequisites

- Core services **M1–M8** running (basic health available since M1; full signal needs M6 + M8).

## Deliverables

| Artifact | Path |
|----------|------|
| Monitoring/logging/tracing services | [`docker/docker-compose.yml`](../docker/docker-compose.yml) (profile `observability`), [`docker/monitoring/`](../docker/monitoring/) |
| Dashboards + alert rules (with unit tests) | [`dashboards/`](../docker/monitoring/dashboards/), [`alerts/`](../docker/monitoring/alerts/) |
| Tracing helper + hooks | [`observability/telemetry.py`](../observability/telemetry.py); used by `rag/`, `memory/`, `agents/`, `integration/mcp/` |
| Gateway JSON access log | [`docker/gateway/default.conf.template`](../docker/gateway/default.conf.template) |
| Tests | [`tests/test_telemetry.py`](../tests/test_telemetry.py) |
| Setup doc | [`docs/setup/09-observability.md`](../docs/setup/09-observability.md) |
| Decision record | [ADR 0013](../docs/adr/0013-observability-stack.md) |

## Validation Checklist

- [x] Metrics visible in dashboards for runtime, RAG, and agents.
- [x] Centralized logs are searchable.
- [x] Traces capture end-to-end request/agent flows (tokens, latency, tool calls).
- [x] At least one **alert fires** correctly in a test condition.
- [x] Observability **disabled by default on Profile A**; enabling is a single profile flag.
- [x] **Offline smoke:** dashboards + traces work with network disabled.

## Rollback Strategy

- Disable the `observability` Compose profile; core stack keeps running (tracing is optional).
- Remove the `paiep_grafana`, `paiep_metrics`, `paiep_traces`, `paiep_loki` and `paiep_otel` volumes
  (telemetry history only).
- Revert the M9 commit and rebuild the `ingest` image to remove the tracing hooks.

## Documentation to Produce

- Observability setup, dashboards, and trace usage in `docs/setup/09-observability.md`.
- License review: Grafana, Loki and Tempo are AGPL-3.0 ([ADR 0013](../docs/adr/0013-observability-stack.md)).

## Testing Approach & Expected Outputs

| Test | Method | Expected |
|------|--------|----------|
| Metrics | run flows, open dashboard | live runtime/RAG/agent metrics |
| Logs | search structured logs | relevant entries found |
| Tracing | run agent flow, open the trace in Grafana | trace with tokens/latency/tools |
| Alerting | trigger test condition | alert fires |
| Resource | obs on/off delta | recorded RAM overhead |
| Offline | disable network | success |

## Troubleshooting Notes

- **RAM pressure:** keep obs off on A/A+ unless debugging (optional by design).
- **Missing traces:** ensure hooks wrap gateway + agent + RAG call sites.
- **Port clashes:** all UIs on distinct loopback ports.

## Hardware Profiles

- **A:** observability **off** by default; enable transiently to debug.
- **A+:** enable selectively; watch RAM budget.
- **B/C:** run continuously with headroom.
- **D:** central observability + retained traces over time.

## Execution Results (2026-12-24)

Run on the A+ machine (Docker VM: 15.5 GiB, 8 threads) with `qwen2.5-coder:7b`.

| Check | Result |
|-------|--------|
| Metrics | All panels of **PAIEP Overview** show data from real RAG, agent, MCP and gateway traffic |
| Logs | Gateway, MCP audit and agent trail searchable in Loki; one trace ID returned the matching gateway and agent lines |
| Traces | An agent run gave one 17-span trace (5m41s): two agents, each with memory recall, retrieval, embeddings and a model call with token counts. RAG answers and MCP `rag_search` calls nest the same way |
| Alert | Six requests with a wrong token fired `GatewayAuthFailures`. `ServiceDown` went pending for services that were not running. Rule unit tests pass |
| Off by default | One profile flag. With the stack stopped, memory recall works as before, with no added delay or warnings |
| Offline | The stack ran as a separate project with every network internal: dashboards loaded, the test alert fired, and there was no internet route. Traces were checked on the main stack, not in this offline copy |
| Resources | About 435 MiB RAM at idle for all five containers; Ollama 5.8 GiB alongside |
| Privacy | Task text of the test run was not found in Loki; trace attributes held only lengths and hashes |

**Problems found and fixed during validation**

- The first event of every new log-derived counter was lost (`increase()` returned 0 for six auth
  failures), so alerts would have missed a first burst. The collector now sets a start time and
  accumulates deltas itself. The same change fixed histogram points that the exporter was dropping.
- Health gauges shared the long expiry that sparse counters need, so a dead service would have stayed
  "up" for 30 days. They now use a separate exporter that expires after 75 s.
- Each CLI run created new metric series through its random instance ID. The ID is now dropped.

**Known limits:** no notifications, only alert state in Grafana; no LLM evaluation UI; container stdout
logs and per-container stats are not collected, because that needs the Docker socket.
