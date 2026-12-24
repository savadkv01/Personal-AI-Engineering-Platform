# PAIEP — helpers shared by bootstrap.sh, backup.sh and restore.sh (sourced, not run). [M10]
# Runs on Linux, WSL2 and Git Bash on Windows.
# shellcheck shell=bash

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCKER_DIR="${REPO_ROOT}/docker"
ENV_FILE="${DOCKER_DIR}/.env"
TAG="$(basename "$0" .sh)"

log()  { printf '\033[36m[%s]\033[0m %s\n' "${TAG}" "$*"; }
warn() { printf '\033[33m[%s] WARN:\033[0m %s\n' "${TAG}" "$*" >&2; }
fail() { printf '\033[31m[%s] ERROR:\033[0m %s\n' "${TAG}" "$*" >&2; exit 1; }

# Git Bash rewrites arguments such as `/v` into Windows paths; docker needs them as written.
dk() { MSYS_NO_PATHCONV=1 docker "$@"; }
compose() { (cd "${DOCKER_DIR}" && dk compose "$@"); }

require_docker() {
  command -v docker >/dev/null 2>&1 || fail "docker not found. Install Docker Desktop (WSL2 backend)."
  docker compose version >/dev/null 2>&1 || fail "Docker Compose v2 not found ('docker compose')."
  docker info >/dev/null 2>&1 || fail "Docker daemon not reachable. Is Docker Desktop running?"
}

# Read docker/.env the way Compose does: variables already set in the shell win.
load_env() {
  local line key value
  [ -f "${ENV_FILE}" ] || fail "docker/.env not found — run scripts/bootstrap.sh first."
  while IFS= read -r line || [ -n "${line}" ]; do
    line="${line%$'\r'}"
    [[ "${line}" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]] || continue
    key="${BASH_REMATCH[1]}"; value="${BASH_REMATCH[2]%%[[:space:]]#*}"
    value="${value%"${value##*[![:space:]]}"}"
    [ -n "${!key+set}" ] || export "${key}=${value}"
  done < "${ENV_FILE}"
  PROJECT="${COMPOSE_PROJECT_NAME:-paiep}"
}

# Image a service uses, as resolved by Compose (defaults in docker-compose.yml, overrides in .env).
image_of() { compose --profile "*" config --images "$1" | head -1; }

sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

# Containers of this project for the given Compose services: running_of <oneoff True|False> <service...>
running_of() {
  local oneoff="$1" s; shift
  for s in "$@"; do
    docker ps -q --filter "label=com.docker.compose.project=${PROJECT}" \
      --filter "label=com.docker.compose.oneoff=${oneoff}" --filter "label=com.docker.compose.service=${s}"
  done
}

# Services that write to the backed-up volumes. One-shot jobs must finish first; editor MCP
# servers may keep running (they only append to the audit log) but need a reload afterwards.
DATA_SERVICES=(postgres qdrant ui paiep-mcp-http)
JOB_SERVICES=(agents ingest memory rag)

refuse_running_jobs() {
  local jobs; jobs="$(running_of True "${JOB_SERVICES[@]}")"
  [ -z "${jobs}" ] || fail "an agent, ingest, memory or RAG job is running; let it finish first."
}

STOPPED=""
stop_data_services() {
  STOPPED="$(running_of False "${DATA_SERVICES[@]}")"
  [ -z "${STOPPED}" ] && return
  log "Stopping data services (they restart automatically)..."
  # shellcheck disable=SC2086  # one argument per container id
  docker stop ${STOPPED} >/dev/null
}
start_data_services() {
  [ -z "${STOPPED}" ] && return
  # shellcheck disable=SC2086
  docker start ${STOPPED} >/dev/null && log "Data services restarted."
  STOPPED=""
}
