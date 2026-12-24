# ADR 0014: v1 Release Baseline and Container Hardening
- Status: Accepted (implements [ADR 0006](0006-security-model.md); completes [ADR 0005](0005-container-topology.md))
- Date: 2026-12-24
- Context: Before M10 the core containers ran as root with all default capabilities and no limits. The
  images pinned in M1–M8 had critical CVEs with fixes available (Qdrant 13, Open WebUI 21, nginx 3,
  Ollama 1). Qdrant (no authentication) and Postgres were published on loopback although ADR 0005 calls
  them internal-only. Secrets had working defaults in the Compose file, and there was no backup.
- Decision:
  - **Every container** drops all capabilities, sets `no-new-privileges`, uses a read-only root
    filesystem, runs as non-root and has memory and PID limits. The one exception is `volume-init`, a
    one-shot root container without network that hands each volume to its non-root user.
  - **Only the gateway, Ollama, Open WebUI and Grafana are published**, on loopback. Ollama stays
    published because editor autocomplete calls it directly. Qdrant and Postgres need the explicit
    [`docker-compose.debug.yml`](../../docker/docker-compose.debug.yml) override.
  - **Secrets have no defaults.** Compose refuses to start without them; `bootstrap.sh` generates them.
  - **Image versions live in `docker-compose.yml`**, not in `docker/.env`, so an update of the repository
    updates them. `.env` can still override one.
  - **`scripts/bootstrap.sh` is the single entry point** for first start and for updates.
  - **Backups are cold volume archives** with checksums and a version manifest. Restore refuses damaged
    or incompatible backups.
  - [`tests/test_compose.py`](../../tests/test_compose.py) enforces these rules in CI.
  - **`shell`, `container` and `web.fetch` agent tools stay off in v1.** Hardening limits the damage a
    tool can do; it is not a reason to enable more of them.
- Alternatives:

  | Topic | Option | Why not |
  |-------|--------|---------|
  | Secrets | Compose secret files / Vault | Anyone who can read container environments already controls Docker. More moving parts, no real gain for one user |
  | Data stores | Keep loopback ports, add a Qdrant API key | Every client would need the key, and the port has no regular user |
  | Backups | `pg_dump` + Qdrant snapshots, no downtime | Two stores from different moments, and Open WebUI's SQLite still needs a stop |
  | Isolation | Rootless Docker, gVisor, a VM per tool | Not available in Docker Desktop or too heavy here; revisit for Profile D |
  | Image pinning | Digests | Stronger, but unreadable and manual to update; tags plus regular scans for v1 |

- Consequences:
  - **Benefits:** no known fixable critical CVE in any running code path; a compromised container is
    confined; one command brings up or updates the platform; restores are rehearsed, not assumed.
  - **Drawbacks:** a plain `docker compose up` on fresh volumes fails with permission errors until
    `bootstrap.sh` has run once; backups stop the data services while files are copied; Qdrant upgrades
    must go one minor version at a time.
  - **Complexity:** low at runtime, moderate in the scripts. **Cost:** $0.
  - **Hardware impact:** none measurable; the full stack peaked at about 6.7 GiB under load.
  - **Future scalability:** Profile D additionally needs TLS, per-user authentication and a host
    firewall before anything listens on the LAN. v1 does not provide these.
