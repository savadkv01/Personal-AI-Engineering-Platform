#!/usr/bin/env bash
# PAIEP — pull default models into Ollama for the active hardware profile. [M1]
# ---------------------------------------------------------------------------
# Reads config/models.yaml + docker/.env, ensures Ollama is running, then pulls
# each non-null model tier for PAIEP_PROFILE. Idempotent (ollama pull is a
# no-op if already present) and offline-friendly after the first pull.
#
# Usage:  scripts/pull-models.sh [--missing] [profile] [model ...]
#   --missing  skip installed models without contacting the registry (works offline)
#   profile   override PAIEP_PROFILE (cpu|gpu|server); default: .env value.
#   model...  pull exactly these tags instead of the catalog (advanced).
# ---------------------------------------------------------------------------
set -euo pipefail

# shellcheck source=scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
MODELS_YAML="${REPO_ROOT}/config/models.yaml"

MISSING=0
if [ "${1:-}" = "--missing" ]; then MISSING=1; shift; fi
load_env
PROFILE="${1:-${PAIEP_PROFILE:-cpu}}"; shift || true

# --- Resolve the model list ------------------------------------------------
if [ "$#" -gt 0 ]; then
  MODELS=("$@")                       # explicit override
else
  [ -f "${MODELS_YAML}" ] || fail "config/models.yaml not found."
  # Minimal, dependency-free YAML read: emit non-null tags for the profile.
  mapfile -t MODELS < <(PROFILE="${PROFILE}" python3 - "${MODELS_YAML}" <<'PY'
import sys, os
profile = os.environ["PROFILE"]
path = sys.argv[1]
in_profiles = False; in_profile = False; base = None
for raw in open(path):
    line = raw.rstrip("\n")
    if not line.strip() or line.lstrip().startswith("#"):
        continue
    indent = len(line) - len(line.lstrip())
    key = line.strip().split(":", 1)[0]
    if indent == 0:
        in_profiles = (key == "profiles"); in_profile = False; continue
    if in_profiles and indent == 2:
        in_profile = (key == profile); base = None; continue
    if in_profile and indent >= 4 and ":" in line:
        _, val = line.strip().split(":", 1)
        val = val.strip().split("#", 1)[0].strip()
        if val and val.lower() != "null":
            print(val)
PY
)
  cr=$'\r'; MODELS=("${MODELS[@]%"${cr}"}")   # Windows Python prints CRLF
fi

[ "${#MODELS[@]}" -gt 0 ] || fail "No models resolved for profile '${PROFILE}'."
log "Profile '${PROFILE}' → models: ${MODELS[*]}"

# --- Ensure Ollama is up ---------------------------------------------------
compose --profile inference up -d --wait ollama

# --- Pull each model -------------------------------------------------------
INSTALLED="$(compose exec -T ollama ollama list | awk 'NR>1 {print $1}')"
for m in "${MODELS[@]}"; do
  if [ "${MISSING}" = 1 ] && grep -qxF -e "${m}" -e "${m}:latest" <<< "${INSTALLED}"; then
    log "${m} is installed"
    continue
  fi
  log "Pulling ${m} ..."
  compose exec -T ollama ollama pull "${m}"
done

# --- Tool calling for Qwen2.5-Coder ----------------------------------------
# These models answer tool requests with bare JSON, without the <tool_call> tags their template
# asks for. Ollama 0.6 accepted that; current versions return it as text and no tool runs. Our
# template asks for bare JSON, and tells the model to answer from a tool result instead of copying
# it or searching again. Same weights and name. Undo: `ollama pull <model>`.
TEMPLATE_FILE="${REPO_ROOT}/config/ollama/qwen2.5-coder.template"
for m in "${MODELS[@]}"; do
  case "${m}" in *-base*) continue ;; qwen2.5-coder:*) ;; *) continue ;; esac
  current="$(compose exec -T ollama ollama show "${m}" --template)"
  [ "${current//$'\r'/}" != "$(cat "${TEMPLATE_FILE}")" ] || continue
  # shellcheck disable=SC2016  # $1 expands inside the container
  { printf 'FROM %s\nTEMPLATE """' "${m}"; cat "${TEMPLATE_FILE}"; printf '"""\n'; } |
    compose exec -T ollama sh -c 'cat > /tmp/Modelfile && ollama create "$1" -f /tmp/Modelfile 2>&1 | tail -1' sh "${m}"
  log "Applied the tool-calling template to ${m}"
done
log "Done."
