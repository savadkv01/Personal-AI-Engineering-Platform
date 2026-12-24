#!/usr/bin/env bash
# PAIEP — restore a backup made by scripts/backup.sh. DESTRUCTIVE. [M10]
# ---------------------------------------------------------------------------
# Verifies checksums first, then REPLACES the content of each volume in the backup.
#
# Usage:  scripts/restore.sh BACKUP_DIR [--yes] [--only db,vectors]
#   --yes         do not ask for confirmation
#   --only LIST   restore only these volumes (keep db + vectors together)
#
# Works on a new machine: run scripts/bootstrap.sh there first. The database password is set to
# the one in the current docker/.env, so the old secrets are not needed.
# To rehearse without touching real data: COMPOSE_PROJECT_NAME=paiep_drill scripts/restore.sh ...
# ---------------------------------------------------------------------------
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SRC=""; YES=0; ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --yes) YES=1 ;;
    --only) ONLY=",${2:?--only needs a list},"; shift ;;
    -*) fail "unknown option '$1' (see the header of this script)" ;;
    *) SRC="$1" ;;
  esac
  shift
done
[ -n "${SRC}" ] || fail "usage: scripts/restore.sh BACKUP_DIR [--yes] [--only db,vectors]"
[ -f "${SRC}/SHA256SUMS" ] || fail "${SRC} is not a complete PAIEP backup (no SHA256SUMS)."
SRC="$(cd "${SRC}" && pwd)"

require_docker
load_env
(cd "${SRC}" && sha256 -c SHA256SUMS >/dev/null 2>&1) || fail "checksum mismatch: the backup is damaged."
log "Checksums OK."
sed 's/^/    /' "${SRC}/MANIFEST"

VOLUMES=()
for f in "${SRC}"/*.tar.gz; do
  v="$(basename "${f}" .tar.gz)"
  if [ -z "${ONLY}" ] || [[ "${ONLY}" == *",${v},"* ]]; then VOLUMES+=("${v}"); fi
done
[ "${#VOLUMES[@]}" -gt 0 ] || fail "nothing to restore."

# Data files only open in a compatible server: same Postgres major; same or next Qdrant minor.
version_in() { sed -nE 's/^[^:]*:v?([0-9]+)\.([0-9]+).*/\1 \2/p' <<< "${1##*/}"; }
saved() { sed -n "s/^$1_image=//p" "${SRC}/MANIFEST"; }
if [[ " ${VOLUMES[*]} " == *" db "* ]]; then
  read -r old _ <<< "$(version_in "$(saved postgres)")"; read -r new _ <<< "$(version_in "$(image_of postgres)")"
  [ "${old}" = "${new}" ] || fail "backup is from Postgres ${old}, this release runs ${new}: see docs/RELEASE.md."
fi
if [[ " ${VOLUMES[*]} " == *" vectors "* ]]; then
  read -r omaj omin <<< "$(version_in "$(saved qdrant)")"; read -r nmaj nmin <<< "$(version_in "$(image_of qdrant)")"
  if [ "${omaj}" != "${nmaj}" ] || [ "${nmin}" -lt "${omin}" ] || [ "${nmin}" -gt $((omin + 1)) ]; then
    fail "vectors are from Qdrant ${omaj}.${omin}; ${nmaj}.${nmin} cannot open them. Restore the rest with
    --only db,memory,kb,ui and rebuild the vectors (docs/RELEASE.md, 'Rebuild the vectors')."
  fi
fi

if [ "${YES}" != 1 ]; then
  printf 'This REPLACES these volumes of project "%s": %s\nType "restore" to continue: ' "${PROJECT}" "${VOLUMES[*]}"
  read -r answer
  [ "${answer}" = "restore" ] || fail "aborted; nothing was changed."
fi

refuse_running_jobs
trap start_data_services EXIT
stop_data_services

HELPER="$(image_of volume-init)"
for v in "${VOLUMES[@]}"; do
  docker volume inspect "${PROJECT}_${v}" >/dev/null 2>&1 || docker volume create \
    --label "com.docker.compose.project=${PROJECT}" --label "com.docker.compose.volume=paiep_${v}" \
    "${PROJECT}_${v}" >/dev/null
  dk run --rm -i --network none --user 0:0 --cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE \
    --cap-add FOWNER --entrypoint sh -v "${PROJECT}_${v}:/v" "${HELPER}" \
    -c 'find /v -mindepth 1 -delete && tar -C /v -xzf -' < "${SRC}/${v}.tar.gz"
  log "  + ${v} restored"
done
compose --profile init run --rm volume-init >/dev/null 2>&1 || fail "could not set volume ownership."
start_data_services

if [[ " ${VOLUMES[*]} " == *" db "* ]]; then
  compose --profile memory up -d --no-deps --wait postgres >/dev/null 2>&1 || fail "Postgres did not start."
  # shellcheck disable=SC2016  # expands inside the container
  printf "ALTER USER paiep PASSWORD :'pw';\n" | compose exec -T postgres \
    sh -c 'psql -q -v ON_ERROR_STOP=1 -v pw="$POSTGRES_PASSWORD" -U paiep -d paiep'
  log "Database password set to the one in docker/.env."
fi
compose --profile mcp up -d --no-deps --wait postgres qdrant >/dev/null 2>&1 \
  || fail "data is in place but Postgres or Qdrant is not healthy: check 'docker logs ${PROJECT}_qdrant'."
log "Restore complete; Postgres and Qdrant are healthy. Reload MCP servers in open editors."
