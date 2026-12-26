# M10 — Security Hardening & Release

> **Milestone:** M10 · **Layer:** Ops · **Anchor:** O8, NFR-021,
> [Phase 05 §5](../docs/phases/05-enterprise-architecture.md), [ADR 0006](../docs/adr/0006-security-model.md) ·
> **Prompt:** [`.github/prompts/implementation/M10-hardening-release.prompt.md`](../.github/prompts/implementation/M10-hardening-release.prompt.md) ·
> **Roadmap:** [`docs/phases/10-implementation-roadmap.md`](../docs/phases/10-implementation-roadmap.md) ·
> **Status:** ✅ Complete — validated 2026-12-24, released as v1.0.0 on 2026-12-26 · **Author role:** Security Architect + DevOps/MLOps

---

## Objectives & Scope

Harden the platform and package a reproducible, documented **v1** local release
([Phase 05 §5](../docs/phases/05-enterprise-architecture.md), [ADR 0006](../docs/adr/0006-security-model.md)).

**In scope**
- **Secrets management:** move secrets from Compose into `.env`/secret files; verify none committed (NFR-022).
- **Container hardening:** non-root, read-only mounts where possible, dropped capabilities, **resource limits**
  (protect the 32 GB budget), and **network segmentation** (internal vs. exposed; loopback-only,
  [ADR 0005](../docs/adr/0005-container-topology.md)).
- **Backup/restore** for vector DB, memory, and UI/config volumes (models re-pullable).
- **One-command bring-up** + documented teardown; **v1** versioning + release docs.
- **OWASP-style checklist** for the local deployment; full end-to-end regression (M0–M9), incl. offline.

**Out of scope:** new features (future roadmap, Phase 12).

## Prerequisites

- Full stack **M0–M9** running.

## Deliverables

| Artifact | Path |
|----------|------|
| Hardened Compose (limits, non-root, segmentation) | [`docker/docker-compose.yml`](../docker/docker-compose.yml), [`docker-compose.debug.yml`](../docker/docker-compose.debug.yml) |
| Hardening rules enforced in CI | [`tests/test_compose.py`](../tests/test_compose.py), [`ci.yml`](../.github/workflows/ci.yml) |
| Backup/restore scripts | [`scripts/backup.sh`](../scripts/backup.sh), [`scripts/restore.sh`](../scripts/restore.sh) |
| Bring-up/teardown + version | [`scripts/bootstrap.sh`](../scripts/bootstrap.sh), [`VERSION`](../VERSION) |
| Setup + release docs | [`docs/setup/10-hardening-release.md`](../docs/setup/10-hardening-release.md), [`docs/RELEASE.md`](../docs/RELEASE.md) |
| ADR | [ADR 0014](../docs/adr/0014-v1-release-baseline.md) |

## Validation Checklist

- [x] No secrets committed; secrets loaded from `.env`/secret files only.
- [x] Containers run non-root with dropped capabilities + resource limits; no OOM under a stress scenario.
- [x] No service listens outside `127.0.0.1`; internal vs. exposed networks segmented.
- [x] Backup → **restore** on a clean environment reproduces working state.
- [x] Single-command bring-up works on a fresh machine matching [`environment.md`](../docs/setup/environment.md).
- [x] OWASP-style checklist passes (or documented, accepted risks).
- [ ] **Full regression:** M0–M9 checklists re-run green, including offline. → *Partly: the main check of
      each milestone passed again, not every item. M7's Continue/Cline checks need a person.*

## Rollback Strategy

- Hardening/limits are config — relax an individual limit via `git restore` if a service is starved.
- Backups enable **restore to a prior known-good state** before any risky change.
- Bring-up scripts are additive; the manual M0–M9 flow remains available.

## Documentation to Produce

- Security review + accepted-risk register + backup/restore + release runbook in
  `docs/setup/10-hardening-release.md` and `docs/RELEASE.md`.
- ADR `docs/adr/0014-v1-release-baseline.md`; confirm [ADR 0006](../docs/adr/0006-security-model.md).

## Testing Approach & Expected Outputs

| Test | Method | Expected |
|------|--------|----------|
| Security | port + secret + image scan; OWASP checklist | loopback-only, no leaked secrets, no critical CVEs |
| Resilience | stress within limits | no OOM; graceful behavior |
| DR | backup then restore on clean env | working state reproduced |
| Release | fresh-machine bring-up | full stack healthy |
| Regression | re-run M0–M9 (offline) | all green |

## Troubleshooting Notes

- **Service starved by limits:** raise the specific `mem_limit`/`cpus`; re-test.
- **Restore fails:** verify volume names + backup integrity (checksums) before trusting DR.
- **CVE in a pinned image:** bump to a patched tag; re-verify license + re-run regression.
- **Bring-up non-idempotent:** ensure scripts detect existing state and skip safely.

## Hardware Profiles

- **A:** tighter limits; obs/UI off; minimal footprint validated.
- **A+:** full stack within 32 GB; the reference hardened target.
- **B/C:** higher limits; GPU services included in scans.
- **D:** add **network hardening** (LAN exposure), always-on backups, central observability
  ([ADR 0100](../docs/adr/0100-gpu-and-reuse-strategy.md), Phase 12).

## Execution Results (2026-12-24)

| Check | Result |
|-------|--------|
| Secrets | gitleaks: no leaks in the full git history. No secret has a default in Compose |
| Privileges | Every running container is non-root, read-only, without capabilities, with memory and PID limits |
| Exposure | Only gateway, Ollama, Open WebUI and Grafana publish a port, all on `127.0.0.1` |
| Image scan | Fixable critical CVEs went from 39 to 1. The remaining one is in `gosu`, which is never executed (accepted risk R7). The PAIEP image went from 147 high to 0 |
| Fresh machine | Clean copy without `.env`: full stack ready in 50 s with images and models already on disk. Clean Linux Docker host, UID 1234, no models: 5m42s |
| Backup → restore | Restored into an empty project: SQL rows and vectors identical by hash. A damaged and an incompatible backup were both refused |
| Offline | All networks internal, no internet route: grounded RAG answer in 2m43s, trace recorded |
| Stress | 7 parallel chats, forced re-ingest, recall and MCP start with every service running: 4 served, 3 rejected with 503 (concurrency cap), no OOM, no restarts, about 6.7 GiB at peak |

**Regression on the upgraded stack**

| Milestone | Check | Result |
|-----------|-------|--------|
| M1 | `bench.py` | 4.16 tok/s (3.58 with Ollama 0.6.2), TTFT 0.28 s, 5.2 GB |
| M2 / M3 | `qdrant-init.sh --verify`, ingest | Pass; unchanged files skipped |
| M4 | `eval.py` | recall@4 = 1.0 (5/5) |
| M5 | `memory check` | Consistent |
| M6 | Agent task, approved | Reviewed, applied to the workspace |
| M7 | `mcp-smoke.py --write` | All five servers pass |
| M8 | Open WebUI 0.13.4 → 0.14.3 | Healthy, tool server connected, existing data migrated. Sign-in, chat and a knowledge base question confirmed by the user on 2026-12-26 |
| M9 | Profile up | Healthy, traces recorded |

**Problems the drills found, now fixed**

- `restore.sh` reported success while Qdrant was crash-looping on files from version 1.12. It now checks
  versions first and service health last.
- Shell scripts were stored without the executable bit, which breaks them on Linux.
- Model names read through Windows Python ended in a carriage return, so installed models were pulled again.

- *Found by the user on 2026-12-26, after the merge:* the Ollama upgrade broke tool calls in Open WebUI
  (shown as JSON text). The regression run had only covered PAIEP's own agents, which use another format.
  Fixed with a prompt template; [`tool-call-check.py`](../scripts/tool-call-check.py) now covers it.

**Decided differently from the plan:** the `shell` and `container` agent tools stay disabled in v1
([ADR 0014](../docs/adr/0014-v1-release-baseline.md)).
