# ADR 0013: Observability Stack and Trace Backend
- Status: Accepted (amends the Monitoring and Logging rows of [ADR 0007](0007-reference-stack.md))
- Date: 2026-12-24
- Context: M9 adds metrics, logs and LLM/agent traces. ADR 0007 chose **Langfuse** for tracing when it
  needed one container plus Postgres. Langfuse is now v4: its Compose deployment runs seven services and
  asks for a VM with at least 4 cores and 16 GiB RAM. The Docker VM on the primary machine has 15.5 GiB
  in total, of which Ollama uses 5.8 GiB with the default 7B model loaded. The old v2 deployment guide
  now redirects to v4.
- Decision:
  - **OpenTelemetry is the only instrumentation.** Apps send OTLP to one local collector and know nothing
    about backends. Spans follow the GenAI semantic conventions (`gen_ai.*`).
  - **Grafana Tempo** stores traces, **Loki** logs, **Prometheus** metrics; **Grafana** is the only UI.
  - One Compose profile, `observability`, off by default. Apps probe the collector at startup and trace
    only if it answers, so the profile is the only switch.
  - **Metrics are derived in the collector** from spans and logs. Most PAIEP processes are one-shot CLIs
    that exit before Prometheus could scrape them.
  - **Existing JSONL audit trails are tailed**, not replaced. They stay the system of record, and this
    also covers the `fs`/`git` MCP servers, which have no network.
  - **No Docker socket** is mounted for logs or container stats: even read-only access to it is
    equivalent to root on the host ([ADR 0006](0006-security-model.md)).
  - **Free text is not exported by default.** Prompts, answers and queries become length + hash. Agent
    trails pass an allow-list, and the collector masks credentials that reach error messages.
- Alternatives:

  | Option | Containers | License | LLM-specific UI | Verdict |
  |--------|-----------:|---------|:---------------:|---------|
  | **Tempo** (in the Grafana stack) | 1 | AGPL-3.0 | No | **Chosen**: smallest addition, same UI and login as metrics and logs |
  | Langfuse v4 | 7 | MIT core | Yes (evals, prompt management) | Does not fit next to a 7B model on the A+ machine; revisit on Profile C/D |
  | Arize Phoenix | 1 | Elastic License 2.0 | Yes | Light, but not OSI open source and a second UI and login |
  | JSONL files only (M6/M7 state) | 0 | — | No | No search across services, no metrics or alerts |

- Consequences:
  - **Benefits:** one trace shows agent → tool → retrieval → model with tokens and latency; logs and
    traces share a trace ID; measured cost is about 435 MiB RAM at idle; nothing leaves the machine.
  - **Drawbacks:** no built-in evaluation or prompt-comparison UI (Phase 11 needs its own harness or
    Langfuse); five more images to keep current; stdout logs of Ollama, Qdrant and Postgres are not
    centralized (`docker logs` still works).
  - **License:** Grafana, Loki and Tempo are AGPL-3.0. Running the unmodified images privately adds no
    obligations; re-check before modifying them or offering them to others as a service. Prometheus and
    the OpenTelemetry Collector are Apache-2.0.
  - **Complexity:** moderate, concentrated in one file:
    [`docker/monitoring/otel-collector.yaml`](../../docker/monitoring/otel-collector.yaml).
  - **Cost:** $0. **Hardware impact:** about 435 MiB RAM and 2.5 GB of images; hard limits total 2 GiB.
  - **Future scalability:** on Profile C/D, add a Langfuse OTLP exporter to the collector. No application
    change is needed.
