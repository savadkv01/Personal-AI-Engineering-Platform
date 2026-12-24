# 10 — Hardening, Backup and Security Review (M10)

> Day-to-day: run `scripts/bootstrap.sh` after every update, `scripts/backup.sh` before every risky
> change. Version history and upgrade steps: [`docs/RELEASE.md`](../RELEASE.md).

## One-command bring-up

```bash
scripts/bootstrap.sh                        # gateway, Ollama, Qdrant, Postgres, models, knowledge base
scripts/bootstrap.sh --ui --observability   # plus Open WebUI and Grafana
```

On Windows without Docker integration in WSL, run it from Git Bash:
`& "C:\Program Files\Git\bin\bash.exe" scripts/bootstrap.sh`.

It creates `docker/.env` with random secrets, builds the image, prepares the volumes, starts the
services, downloads missing models (about 6 GB the first time), ingests `knowledge/` and checks that the
gateway rejects requests without a token. Running it again changes nothing that already exists.

Port 11434 is often taken by a native Ollama: set `OLLAMA_HOST_PORT` in `docker/.env` and re-run.

**Stop:** `cd docker && docker compose --profile "*" down` keeps all data.
**Remove everything, including data:** `make -C docker nuke CONFIRM=yes`.

## What is hardened

```mermaid
flowchart LR
    subgraph Host["Host · 127.0.0.1 only"]
        C["Editors · browser · CLI"]
    end
    subgraph Edge["edge network"]
        GW["gateway<br/>token + concurrency cap"]
        OL["Ollama<br/>autocomplete, no token"]
        UI["Open WebUI · login"]
        GR["Grafana · login"]
    end
    subgraph Backend["backend network · no internet"]
        Q[("Qdrant")]
        P[("Postgres")]
        PY["RAG · memory · agents · MCP"]
        OBS["Collector · Tempo · Loki · Prometheus"]
    end
    C --> GW & OL & UI & GR
    GW --> OL
    UI --> GW
    PY --> GW & Q & P
    GR --> OBS
```

| Control | Setting |
|---------|---------|
| User | Non-root everywhere; `volume-init` is a one-shot exception without network |
| Privileges | `cap_drop: ALL`, `no-new-privileges`, read-only root filesystem, temporary files in memory |
| Limits | 512 processes per container; memory per service (Ollama 10 GB via `OLLAMA_MEM_LIMIT`, others 64 MB–3 GB) |
| Network | Data stores have no route to the internet and no host port |
| Secrets | Only in `docker/.env` (git-ignored); no defaults |
| Enforcement | [`tests/test_compose.py`](../../tests/test_compose.py), gitleaks and shellcheck in [CI](../../.github/workflows/ci.yml) |

To inspect Qdrant or Postgres from the host, add
[`docker-compose.debug.yml`](../../docker/docker-compose.debug.yml) for as long as you need it.

**Linux:** Python containers run as `PAIEP_UID`/`PAIEP_GID`. `bootstrap.sh` sets them to your user, so
that approved agent changes can be written to your workspace.

## Backup and restore

```bash
scripts/backup.sh                    # → ~/paiep-backups/paiep-<time>/
scripts/restore.sh <that directory>  # asks for confirmation, then REPLACES the data
```

| Included | Not included |
|----------|--------------|
| Postgres (memory, agent tasks), Qdrant vectors, audit trails, Open WebUI accounts and chats | `docker/.env` (**keep your secrets separately**), models (`--models` adds them), telemetry history, `knowledge/` files (in git) |

- Postgres, Qdrant and Open WebUI are stopped while files are copied. That took about two minutes here,
  almost all of it for 1 GB of Open WebUI data. Reload MCP servers in open editors afterwards.
- Backups are **not encrypted** and contain private data. Store them on an encrypted disk.
- `restore.sh` verifies checksums and versions before touching anything. It sets the database password to
  the one in the current `docker/.env`, so a new machine does not need the old password.
- Rehearse it without risk by restoring into a second project with its own volumes:

  ```bash
  export COMPOSE_PROJECT_NAME=paiep_drill GATEWAY_HOST_PORT=18081 OLLAMA_HOST_PORT=21434
  scripts/restore.sh ~/paiep-backups/<backup> --yes
  docker compose -f docker/docker-compose.yml --profile "*" down -v    # removes paiep_drill only
  unset COMPOSE_PROJECT_NAME GATEWAY_HOST_PORT OLLAMA_HOST_PORT
  ```

There is no schedule. For a weekly backup, call `backup.sh` from cron or Windows Task Scheduler and
delete old directories yourself.

## Security review (2026-12-24)

### OWASP Top 10:2025

| Risk | Status in v1 |
|------|--------------|
| A01 Broken access control | Gateway token; UI and Grafana logins; agent and MCP path/scope policies. Scope is chosen by the client, not authenticated (R3) |
| A02 Security misconfiguration | Hardened containers, loopback only, no default secrets, checked in CI |
| A03 Software supply chain failures | Pinned versions; image, secret and dependency scans. Tags, not digests (R5) |
| A04 Cryptographic failures | No TLS: traffic never leaves the machine. Backups are unencrypted (R4) |
| A05 Injection | Parameterized SQL; tool commands use argument lists, never a shell. Prompt injection: see LLM01 |
| A06 Insecure design | Threat model in [Phase 05 §5](../phases/05-enterprise-architecture.md); human approval before writes |
| A07 Authentication failures | Single-user scope; random 256-bit secrets; repeated 401s raise an alert (M9) |
| A08 Software or data integrity failures | Backup checksums; hash-pinned `pip`; Ollama verifies model digests |
| A09 Logging and alerting failures | Audit trails for agents and MCP; searchable logs and alerts with the M9 stack |
| A10 Mishandling of exceptional conditions | Policies deny by default; memory and telemetry fail soft; Compose refuses missing secrets |

### OWASP Top 10 for LLM Applications 2025

| Risk | Status in v1 |
|------|--------------|
| LLM01 Prompt injection | Retrieved text is delimited as data; the real protection is that injected text cannot trigger writes without approval (R1) |
| LLM02 Sensitive information disclosure | Local models only; secrets are never readable by tools; logs hold hashes, not prompts |
| LLM03 Supply chain | Models from the official Ollama library |
| LLM04 Data and model poisoning | Only files you ingest enter the knowledge base; every chunk records its source |
| LLM05 Improper output handling | JSON schema, path policy, syntax checks and review before anything is applied |
| LLM06 Excessive agency | Allow-lists per persona; `shell`, `container`, `web.fetch` off; writes need approval |
| LLM07 System prompt leakage | Prompts contain no secrets and are public in this repository |
| LLM08 Vector and embedding weaknesses | Scope filters; Qdrant not reachable from the host |
| LLM09 Misinformation | Citations, refusal when nothing relevant is found; still check important answers |
| LLM10 Unbounded consumption | Concurrency cap, step and call budgets, timeouts, memory limits |

### Accepted risks

| # | Risk | Why accepted | Revisit when |
|---|------|--------------|--------------|
| R1 | A manipulated document can mislead an agent's proposal or answer | Cannot be fully prevented with current models; you review every diff | Tools that write without approval are considered |
| R2 | Any program on this machine can use Ollama's port without a token, including deleting models | Editor autocomplete needs it; models can be pulled again | Multi-user host |
| R3 | `PAIEP_SCOPE` separates projects but does not authenticate them | Single user | Multi-user host |
| R4 | Backups and volumes are not encrypted by PAIEP | Use BitLocker or LUKS on the disk | Backups leave the machine |
| R5 | Images are pinned by tag; a tag could be replaced upstream | Official publishers; regular scans | Automated updates |
| R6 | Approved `test.run` actions execute model-written code in a container that can reach Postgres and Qdrant | Only after you approve; no internet, no host access except the workspace | `shell` is enabled |
| R7 | The Postgres image contains one critical CVE in `gosu` (CVE-2025-68121) | Never executed: the container already starts as non-root | The base image updates it |
| R8 | High-severity CVEs remain in several images | No critical ones; services are not exposed beyond this machine | Next update |

Run `make -C docker scan` monthly, or before enabling a new service.

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `Permission denied` in a container log after an update | Run `scripts/bootstrap.sh`; it repairs volume ownership |
| `required variable GATEWAY_TOKEN is missing` | Run `scripts/bootstrap.sh` |
| A service restarts with exit code 137 | Memory limit reached: raise it (`OLLAMA_MEM_LIMIT` for larger models) |
| Qdrant restarts in a loop after an update | It skipped a version: see [Rebuild the vectors](../RELEASE.md#rebuild-the-vectors) |
| Agents cannot write to the workspace (Linux) | `PAIEP_UID`/`PAIEP_GID` in `docker/.env` must match `id -u`/`id -g`; then run `bootstrap.sh` |
| `Read-only file system: …/static/…` in the Open WebUI log | Harmless: it cannot replace its own icons |
| MCP tools stopped working after an update, backup or restore | Reload the MCP servers in the editor |

## References

- [ADR 0006](../adr/0006-security-model.md) · [ADR 0014](../adr/0014-v1-release-baseline.md) ·
  [M10 milestone](../../implementation/M10-hardening-release.md)
- [OWASP Top 10:2025](https://owasp.org/Top10/2025/) ·
  [OWASP Top 10 for LLM Applications](https://genai.owasp.org/llm-top-10/)
- [Docker Engine security](https://docs.docker.com/engine/security/) ·
  [Upgrading Qdrant](https://qdrant.tech/documentation/upgrades/)
