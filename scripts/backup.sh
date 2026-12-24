#!/usr/bin/env bash
# PAIEP — back up all user data to one directory. [M10]
# ---------------------------------------------------------------------------
# Consistent cold copy: Postgres, Qdrant and the UI stop while the files are copied, so SQL rows,
# vectors and chats belong to the same moment, then restart (also when the backup fails).
#
# Usage:  scripts/backup.sh [--models] [--dest DIR]
#   --models    also save the Ollama models (several GB; they can be pulled again)
#   --dest DIR  parent directory (default: $PAIEP_BACKUP_DIR or ~/paiep-backups)
#
# The result contains private data in plain form. docker/.env is NOT included: keep a copy of
# your secrets separately. Restore with scripts/restore.sh.
# ---------------------------------------------------------------------------
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

VOLUMES=(db vectors memory kb ui)
DEST=""
while [ $# -gt 0 ]; do
  case "$1" in
    --models) VOLUMES+=(models) ;;
    --dest) DEST="${2:?--dest needs a directory}"; shift ;;
    *) fail "unknown option '$1' (see the header of this script)" ;;
  esac
  shift
done

require_docker
load_env
DEST="${DEST:-${PAIEP_BACKUP_DIR:-${HOME}/paiep-backups}}"
case "$(mkdir -p "${DEST}" && cd "${DEST}" && pwd)/" in
  "${REPO_ROOT}"/*) fail "choose a directory outside the repository: agents and editors can read files in it." ;;
esac
umask 077
OUT="${DEST}/${PROJECT}-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "${OUT}.partial"

refuse_running_jobs
trap start_data_services EXIT
stop_data_services

HELPER="$(image_of volume-init)"
for v in "${VOLUMES[@]}"; do
  if ! docker volume inspect "${PROJECT}_${v}" >/dev/null 2>&1; then
    log "  - ${v}: no such volume (skipped)"
    continue
  fi
  dk run --rm --network none --user 0:0 --cap-drop ALL --cap-add DAC_READ_SEARCH --entrypoint tar \
    -v "${PROJECT}_${v}:/v:ro" "${HELPER}" -C /v -czf - . > "${OUT}.partial/${v}.tar.gz"
  gzip -t "${OUT}.partial/${v}.tar.gz"
  log "  + ${v}: $(du -h "${OUT}.partial/${v}.tar.gz" | cut -f1)"
done
start_data_services

{
  echo "paiep_version=$(cat "${REPO_ROOT}/VERSION" 2>/dev/null || echo unknown)"
  echo "created=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "project=${PROJECT}"
  echo "commit=$(git -C "${REPO_ROOT}" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "postgres_image=$(image_of postgres)"
  echo "qdrant_image=$(image_of qdrant)"
} > "${OUT}.partial/MANIFEST"
(cd "${OUT}.partial" && sha256 ./*.tar.gz MANIFEST > SHA256SUMS)
mv "${OUT}.partial" "${OUT}"     # a directory without .partial is always complete
log "Backup complete: ${OUT}"
