# 09 — Observability (M9)

> **Optional and off by default.** Start it to see what the platform is doing and why something is slow;
> stop it to get the RAM back. Nothing else depends on it.

## What runs

```mermaid
flowchart LR
    subgraph Apps["PAIEP services"]
        PY["RAG · memory · agents · MCP · ingest"]
        GW["Gateway (nginx)"]
        AUD[("Audit JSONL<br/>agent trails · MCP calls")]
    end
    PY -->|OTLP traces| COL["OTel Collector<br/>mask · derive metrics"]
    GW -->|JSON access log| COL
    AUD -->|tail, read-only| COL
    COL --> TEMPO["Tempo · traces"]
    COL --> LOKI["Loki · logs"]
    COL -->|scraped| PROM["Prometheus · metrics + alerts"]
    TEMPO --> GRAF["Grafana<br/>127.0.0.1:3000"]
    LOKI --> GRAF
    PROM --> GRAF
```

Only Grafana is published, on loopback. The reasons for this stack, and for using Tempo instead of the
originally planned Langfuse, are in [ADR 0013](../adr/0013-observability-stack.md).

## Start

1. Set `GRAFANA_ADMIN_PASSWORD` in `docker/.env`. Grafana refuses to start without it.
2. Once, after updating to M9: rebuild the Python image and recreate the gateway so it writes its log.

   ```bash
   cd docker
   docker compose --profile ingest build ingest
   docker compose --profile gateway up -d gateway
   ```

3. Start the stack and open <http://127.0.0.1:3000> (user `admin`):

   ```bash
   make obs-up      # or: docker compose --profile observability up -d
   ```

Processes decide at startup whether to trace. One-shot commands (`make ask`, `make agent-run`) pick it
up at once. Restart long-running ones: reload the MCP servers in your editor, and for Open WebUI run
`docker compose --profile ui restart paiep-mcp-http`.

`make obs-down` stops everything and keeps the history.

## Use it

| Question | Where |
|----------|-------|
| Is everything up? How much RAM is left? | **PAIEP Overview** → Health |
| Why was this answer or agent run slow? | **PAIEP Traces and Logs** → click the trace ID. Each bar is one step; model calls show input and output tokens |
| What did agent task `2fa0…` do? | Same dashboard: paste the task ID in **Search** |
| Which log lines belong to this trace? | Paste the trace ID in **Search**, or use the log icon next to a span |
| What is alerting? | **Alerting → Alert rules** |

Useful TraceQL queries in **Explore → Tempo**:

```text
{ status = error }
{ name = "agent.run" && span.paiep.task.status = "awaiting_approval" }
{ span.gen_ai.usage.input_tokens > 2000 }
{ name = "rag.answer" && span.paiep.rag.grounded = false }
```

And LogQL in **Explore → Loki**:

```text
{service_name="paiep-gateway"} | json | status >= 400
{service_name="paiep-agent-trace"} | json | kind = "llm.call" | latency_ms > 120000
{service_name="paiep-mcp-audit"} | json | outcome = "denied"
```

### Reading the numbers

- **Effective output speed** divides output tokens by the whole call time, prompt processing included.
  It is lower than the raw speed in [`benchmarks/m1`](../../benchmarks/m1/README.md).
- **Token counts** cover PAIEP's own services. Continue and Open WebUI traffic appears in the gateway
  panels (requests, latency) but not in the token panels.
- Counts can be fractional or slightly high: Prometheus extrapolates `increase()` to the window edges.
- Averages and p95 values cover the selected time range. Widen it if a panel is empty.

## Privacy

| Data | Exported as |
|------|-------------|
| Prompts, answers, search queries, tasks | Length + SHA-256 prefix |
| Agent trail | Allow-listed operational fields; no task text, tool input or model output |
| MCP audit | As written in M7 (free text already hashed) |
| Gateway log | Method, path, status, timing, sizes, client; no headers, query strings or bodies |
| Credentials inside error messages | Masked in the app, and again in the collector |

A hash does not hide a short, guessable text; it only shows whether two texts were equal.

To debug prompts, set `PAIEP_TRACE_CONTENT=true` in `docker/.env`. Prompt and answer text (up to 4,000
characters each) is then stored in Tempo for 14 days. Turn it off afterwards.

## Alerts

Rules are in [`paiep.rules.yaml`](../../docker/monitoring/alerts/paiep.rules.yaml). Alerts only appear in
Grafana; no notifications are sent.

| Alert | Fires when |
|-------|-----------|
| `ServiceDown` | Gateway, Ollama, Qdrant or Postgres does not answer for 2 min (also when you stopped it on purpose) |
| `TelemetryTargetDown` | Prometheus cannot scrape part of this stack for 5 min |
| `GatewayServerErrors` | Any 5xx in 10 min: Ollama down, timeout, or concurrency limit |
| `GatewayAuthFailures` | 5 or more 401s in 10 min |
| `ModelCallFailing` | Any failed chat or embedding call in 15 min |
| `ModelCallsSlow` | Average chat call over 15 min within the last hour (half the gateway timeout) |
| `DockerMemoryHigh` | Docker VM above 90 % RAM for 5 min |

To see one fire, send six requests with a wrong token and wait about 30 seconds:

```bash
for i in 1 2 3 4 5 6; do curl -s -o /dev/null -H "Authorization: Bearer wrong" http://127.0.0.1:8081/v1/models; done
```

After editing anything in [`docker/monitoring/`](../../docker/monitoring/), run `make obs-check`. It
validates the collector and Prometheus configs and runs the alert unit tests. Then restart the
container concerned; dashboards reload on their own within 30 seconds.

## Cost and retention

Measured on the A+ machine at idle: Grafana 119 MiB, Loki 104, collector 89, Tempo 77, Prometheus 46,
**about 435 MiB in total**. The images take about 2.5 GB of disk. Traces and logs are kept 14 days,
metrics 30 days or 1 GB.

| Profile | Recommendation |
|---------|----------------|
| **A** (16 GB, CPU) | Off. Start it for a debugging session, then `make obs-down` |
| **A+** (this machine) | On when needed; fits next to the 7B model. Stop the `ui` profile first if RAM is tight |
| **B / C** | Can stay on |
| **D** | Always on. Raise retention; consider adding Langfuse through the collector |

The gateway appends to `gateway.jsonl` even while this stack is off (about 250 bytes per request).
`docker exec paiep_gateway truncate -s 0 /var/log/paiep/gateway.jsonl` empties it safely.

## Rollback

```bash
make obs-down
docker volume rm paiep_grafana paiep_metrics paiep_traces paiep_loki paiep_otel   # optional: history only
```

Tracing in the apps goes quiet by itself. To force it off, set `PAIEP_OTLP_ENDPOINT=` (empty) in
`docker/.env`. The audit trails in `paiep_memory` are never modified; the collector mounts them read-only.

## Troubleshooting

| Symptom | Check |
|---------|-------|
| Grafana keeps restarting | `docker logs paiep_grafana`; usually `GRAFANA_ADMIN_PASSWORD` is not set |
| Password change in `.env` has no effect | It applies on the first start only: `docker exec paiep_grafana grafana cli admin reset-admin-password <new>` |
| No traces | The process started before the collector: restart it. Or the image predates M9: rebuild it |
| A run is missing from Tempo | Traces appear when their spans end; a 5-minute model call shows up 5 minutes later |
| No gateway log or metrics | Recreate the gateway once (step 2 above) |
| Port 3000 is taken | Set `GRAFANA_HOST_PORT` in `docker/.env` |
| `fs`/`git` MCP calls have no trace | Expected: those servers have no network. They are in the audit log and the MCP panels |
| Counters dropped to zero | The collector restarted; counters live in its memory. Graphs handle this correctly |
| Missing logs of Ollama, Qdrant or Postgres | Not collected (no Docker socket). Use `docker logs <container>` |

## References

- [ADR 0013](../adr/0013-observability-stack.md) · [M9 milestone](../../implementation/M9-observability.md)
- [OpenTelemetry GenAI semantic conventions](https://opentelemetry.io/docs/specs/semconv/gen-ai/)
- [OpenTelemetry Collector](https://opentelemetry.io/docs/collector/) ·
  [Tempo](https://grafana.com/docs/tempo/latest/) · [Loki](https://grafana.com/docs/loki/latest/) ·
  [Prometheus](https://prometheus.io/docs/)
- [Langfuse self-hosting requirements](https://langfuse.com/self-hosting/deployment/docker-compose)
