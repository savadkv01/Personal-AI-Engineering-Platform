#!/usr/bin/env bash
# PAIEP — one-command bring-up; also run it after every update. [M0, M10]
# ---------------------------------------------------------------------------
# Creates docker/.env with random secrets, builds the image, prepares volume ownership, starts
# the core services, pulls missing models, creates the vector collections, ingests knowledge/
# and checks the result. Idempotent: existing secrets, data and models are kept.
# Runs on Linux, WSL2 and Git Bash on Windows. Needs internet the first time (images, models).
#
# Usage:  scripts/bootstrap.sh [--ui] [--observability] [--no-models]
#   --ui              also start Open WebUI (M8)
#   --observability   also start the Grafana stack (M9)
#   --no-models       skip the model download (several GB) and the ingestion that needs it
#
# Stop everything (data is kept):  cd docker && docker compose --profile "*" down
# ---------------------------------------------------------------------------
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

UI=0; OBS=0; MODELS=1
for arg in "$@"; do
  case "${arg}" in
    --ui) UI=1 ;;
    --observability) OBS=1 ;;
    --no-models) MODELS=0 ;;
    *) fail "unknown option '${arg}' (see the header of this script)" ;;
  esac
done

# 1. Prerequisites --------------------------------------------------------
require_docker
log "PAIEP $(cat "${REPO_ROOT}/VERSION") on $(docker --version)"

# 2. docker/.env ----------------------------------------------------------
env_get() { sed -n "s/\r$//; s/^$1=\([^#]*\).*/\1/p" "${ENV_FILE}" | tail -1 | sed 's/[[:space:]]*$//'; }
env_set() { # replace the first `KEY=` line or append one; the value only contains [a-z0-9-]
  if grep -q "^$1=" "${ENV_FILE}"; then
    sed "s/^$1=.*/$1=$2/" "${ENV_FILE}" > "${ENV_FILE}.tmp" && cat "${ENV_FILE}.tmp" > "${ENV_FILE}"
    rm -f "${ENV_FILE}.tmp"
  else
    printf '\n%s=%s\n' "$1" "$2" >> "${ENV_FILE}"
  fi
}
random_secret() { printf 'p%s' "$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')"; }

if [ ! -f "${ENV_FILE}" ]; then
  (umask 077; cp "${DOCKER_DIR}/.env.example" "${ENV_FILE}")
  log "Created docker/.env"
  if [ "$(git -C "${REPO_ROOT}" config core.autocrlf 2>/dev/null)" = true ]; then env_set PAIEP_GIT_AUTOCRLF true; fi
  # On Linux, bind mounts keep host ownership: agents must write as you.
  if [ "$(uname -s)" = Linux ] && [ "$(id -u)" -ne 0 ]; then
    env_set PAIEP_UID "$(id -u)"; env_set PAIEP_GID "$(id -g)"
  fi
fi
project="${COMPOSE_PROJECT_NAME:-$(env_get COMPOSE_PROJECT_NAME)}"
for key in GATEWAY_TOKEN POSTGRES_PASSWORD WEBUI_SECRET_KEY MCP_UI_API_KEY GRAFANA_ADMIN_PASSWORD; do
  case "$(env_get "${key}")" in
    "" | paiep-local-dev-token | change-me-local-only | replace-with-*)
      if [ "${key}" = POSTGRES_PASSWORD ] && docker volume inspect "${project:-paiep}_db" >/dev/null 2>&1; then
        warn "POSTGRES_PASSWORD is empty or a placeholder but a database exists: set the real one."
        continue
      fi
      env_set "${key}" "$(random_secret)"
      log "Generated ${key}" ;;
  esac
done
load_env
if grep -qE '^(OLLAMA|GATEWAY|QDRANT|POSTGRES|OPENWEBUI)_IMAGE=' "${ENV_FILE}"; then
  warn "docker/.env pins image versions, so updates in docker-compose.yml are ignored for:"
  grep -E '^(OLLAMA|GATEWAY|QDRANT|POSTGRES|OPENWEBUI)_IMAGE=' "${ENV_FILE}" | sed 's/^/    /' >&2
fi
[ "${BIND_HOST:-127.0.0.1}" = 127.0.0.1 ] || warn "BIND_HOST=${BIND_HOST}: services are reachable from other machines."
compose --profile "*" config -q

# 3. Image + volumes ------------------------------------------------------
log "Building the Python image (cached after the first time)..."
if ! compose --profile ingest build ingest >/dev/null 2>&1; then
  docker image inspect "${PROJECT}_ingest" >/dev/null 2>&1 || {
    compose --profile ingest build ingest; fail "image build failed."; }
  warn "image build failed (offline?); continuing with the existing image."
fi
compose --profile init run --rm volume-init >/dev/null 2>&1 || fail "could not set volume ownership."

# 4. Core services --------------------------------------------------------
log "Starting gateway, Ollama, Qdrant and Postgres..."
compose --profile mcp up -d --wait gateway ollama qdrant postgres
if [ "${MODELS}" = 1 ]; then bash "${REPO_ROOT}/scripts/pull-models.sh" --missing; fi
bash "${REPO_ROOT}/scripts/qdrant-init.sh"
if [ "${MODELS}" = 1 ]; then
  log "Ingesting knowledge/ (unchanged files are skipped)..."
  compose --profile ingest run --rm -T ingest knowledge | tail -3
fi
if [ "${UI}" = 1 ]; then log "Starting Open WebUI..."; compose --profile ui up -d --wait ui; fi
if [ "${OBS}" = 1 ]; then log "Starting observability..."; compose --profile observability up -d --wait; fi

# 5. Check ----------------------------------------------------------------
compose --profile agents run --rm -T --no-deps --entrypoint python agents - <<'PY'
import json, os, urllib.error, urllib.request
url = os.environ["ROUTER_BASE_URL"] + "/models"
req = urllib.request.Request(url, headers={"Authorization": "Bearer " + os.environ["GATEWAY_TOKEN"]})
models = [m["id"] for m in json.load(urllib.request.urlopen(req, timeout=15))["data"] or []]
try:
    urllib.request.urlopen(url, timeout=15)
    raise SystemExit("gateway accepted a request without a token")
except urllib.error.HTTPError as exc:
    assert exc.code == 401, exc.code
print("[bootstrap] gateway OK, models:", ", ".join(models) or "none")
PY
log "Ready: gateway http://127.0.0.1:${GATEWAY_HOST_PORT:-8081}/v1 (token: GATEWAY_TOKEN in docker/.env)"
if [ "${UI}" = 1 ]; then log "       Open WebUI http://127.0.0.1:${OPENWEBUI_HOST_PORT:-8082}"; fi
if [ "${OBS}" = 1 ]; then log "       Grafana http://127.0.0.1:${GRAFANA_HOST_PORT:-3000} (admin / GRAFANA_ADMIN_PASSWORD)"; fi
