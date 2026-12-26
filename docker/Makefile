# PAIEP — stack lifecycle (M0) + RAG workflow shortcuts (M2–M4).
# Run from repo root:  make -C docker <target>   (or `cd docker && make <target>`)
# Requires Docker Desktop + Compose v2 (see ../docs/setup/environment.md).

COMPOSE ?= docker compose
PROFILE ?= core
PROJECT ?= paiep
ARGS    ?=

.DEFAULT_GOAL := help
.PHONY: help config up down ps logs health restart clean nuke \
        build qdrant-init ingest ask eval bench test memory migrate agent agent-run \
        mcp-up mcp-list mcp-smoke workspace ui-up ui-down ui-logs \
        obs-up obs-down obs-logs obs-check bootstrap backup restore scan tool-check

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
	  awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

bootstrap: ## First start and updates: secrets, build, volumes, core services, models. ARGS="--ui --observability"
	../scripts/bootstrap.sh $(ARGS)

backup: ## Back up database, vectors, memory and UI data. ARGS="--models --dest DIR"
	../scripts/backup.sh $(ARGS)

restore: ## DESTRUCTIVE: restore a backup. DIR=<backup dir> [ARGS="--yes --only db,vectors"]
	@if [ -z "$(DIR)" ]; then echo 'Usage: make restore DIR=<backup directory> [ARGS=...]'; exit 1; fi
	../scripts/restore.sh "$(DIR)" $(ARGS)

tool-check: ## Check that model tool calls work through the gateway (Open WebUI, Continue). Minutes on CPU
	$(COMPOSE) --profile agents run --rm -T --no-deps --entrypoint python agents - < ../scripts/tool-call-check.py

scan: ## Scan all images for fixable critical CVEs (downloads the Trivy database)
	@for i in $$($(COMPOSE) --profile "*" config --images | sort -u); do echo "== $$i"; \
	  docker run --rm -v /var/run/docker.sock:/var/run/docker.sock:ro -v $(PROJECT)_trivy:/root/.cache \
	    aquasec/trivy:0.77.0 image --quiet --severity CRITICAL --ignore-unfixed "$$i"; done

config: ## Validate the Compose file (lint)
	$(COMPOSE) config -q && echo "compose config OK"

up: ## Start the stack for PROFILE (default: core)
	$(COMPOSE) --profile $(PROFILE) up -d

down: ## Stop the stack (keeps named volumes / data)
	$(COMPOSE) --profile "*" down

ps: ## Show service status
	$(COMPOSE) --profile "*" ps

logs: ## Follow logs for PROFILE
	$(COMPOSE) --profile $(PROFILE) logs -f

health: ## Show health/status of PAIEP containers
	docker ps --filter "name=$(PROJECT)_" \
	  --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

restart: down up ## Restart the stack

clean: ## Preview volume removal (safe: dry run)
	@echo "Would remove volumes:"; docker volume ls -q --filter "name=$(PROJECT)_"

nuke: ## DESTRUCTIVE: stop and remove volumes (data loss). Requires CONFIRM=yes
	@if [ "$(CONFIRM)" != "yes" ]; then echo "Refusing: re-run with CONFIRM=yes"; exit 1; fi
	$(COMPOSE) --profile "*" down -v

# --- RAG workflow (M2–M4) ----------------------------------------------------

build: ## Rebuild the ingest/rag image (needed after rag/ or scripts/ code changes)
	$(COMPOSE) --profile ingest build ingest

qdrant-init: ## Create Qdrant collections + payload indexes (M2). ARGS=--verify for smoke test
	../scripts/qdrant-init.sh $(ARGS)

ingest: ## Ingest the corpus (M3). e.g. ARGS="knowledge --prune" (default: knowledge)
	$(COMPOSE) --profile ingest run --rm ingest $(ARGS)

ask: ## Grounded RAG answer (M4). Q="question" [ARGS="--scope global --json"]
	@if [ -z "$(Q)" ]; then echo 'Usage: make ask Q="your question" [ARGS=...]'; exit 1; fi
	$(COMPOSE) --profile rag run --rm rag "$(Q)" $(ARGS)

eval: ## Retrieval recall@k eval (M4). ARGS="--k 4 --json" / "--answers"
	$(COMPOSE) --profile rag run --rm --entrypoint python rag /app/benchmarks/m4/eval.py $(ARGS)

bench: ## Inference benchmark (M1). ARGS="<model> <runs>"
	../benchmarks/m1/run-bench.sh $(ARGS)

memory: ## Memory CLI (M5). ARGS='recall "query" --scope project:x' (see: ARGS=--help)
	$(COMPOSE) --profile memory run --rm memory $(ARGS)

migrate: ## Memory schema migrations (M5). ARGS=status|up|down (default: status)
	$(COMPOSE) --profile memory run --rm memory migrate $(or $(ARGS),status)

agent: ## Agent CLI (M6). ARGS='personas --all' | 'approve <id>' | 'list' (see ARGS=--help)
	$(COMPOSE) --profile agents run --rm agents $(ARGS)

agent-run: ## Run an agent task (M6). T="task" [ARGS="--scope project:x --agent architect"]
	@if [ -z "$(T)" ]; then echo 'Usage: make agent-run T="your task" [ARGS=...]'; exit 1; fi
	$(COMPOSE) --profile agents run --rm agents run "$(T)" $(ARGS)

# --- VS Code integration / MCP (M7) -------------------------------------------

mcp-up: ## Start the shared backend the MCP servers use (gateway, ollama, qdrant, postgres)
	$(COMPOSE) --profile mcp up -d gateway qdrant postgres

mcp-list: ## Capability check: tools each MCP server registers. ARGS="fs git" (default: all)
	$(COMPOSE) --profile mcp run --rm -T --no-deps mcp-local $(or $(ARGS),all) --list

mcp-smoke: ## Launch every MCP server like an editor and probe it (host: pip install -r requirements-dev.txt)
	cd .. && python scripts/mcp-smoke.py --compose "$(COMPOSE)" $(ARGS)

workspace: ## Scaffold editor config into a repo. DIR=../my-repo NAME=my-repo [ARGS="copilot=disabled"]
	@if [ -z "$(DIR)" ]; then echo 'Usage: make workspace DIR=<parent dir> NAME=<repo name> [ARGS=...]'; exit 1; fi
	cookiecutter $(abspath ../templates/workspace) -o "$(DIR)" --no-input --overwrite-if-exists \
	  --skip-if-file-exists project_name="$(NAME)" project_slug="$(NAME)" paiep_home="$(abspath ..)" $(ARGS)

ui-up: ## Start the optional local Open WebUI client + PAIEP tool bridge (M8)
	$(COMPOSE) --profile ui up -d ui

ui-down: ## Stop the M8 UI and its MCP-to-OpenAPI bridge (preserves UI data)
	$(COMPOSE) --profile ui stop ui paiep-tools-api

ui-logs: ## Follow Open WebUI and PAIEP tool bridge logs (M8)
	$(COMPOSE) --profile ui logs -f ui paiep-tools-api

# --- Observability (M9) --------------------------------------------------------

OBS_SERVICES = otel-collector tempo loki prometheus grafana

obs-up: ## Start metrics, logs, traces + Grafana (M9). Needs GRAFANA_ADMIN_PASSWORD in .env
	$(COMPOSE) --profile observability up -d

obs-down: ## Stop the M9 stack (keeps its history; everything else keeps running)
	$(COMPOSE) --profile observability stop $(OBS_SERVICES)

obs-logs: ## Follow the M9 stack's own logs
	$(COMPOSE) --profile observability logs -f $(OBS_SERVICES)

obs-check: ## Validate the collector + Prometheus config and run the alert unit tests
	$(COMPOSE) --profile observability run --rm --no-deps otel-collector validate --config=/etc/otelcol/config.yaml
	$(COMPOSE) --profile observability run --rm --no-deps --entrypoint promtool prometheus \
	  check config /etc/prometheus/prometheus.yml
	$(COMPOSE) --profile observability run --rm --no-deps --entrypoint promtool prometheus \
	  test rules /etc/prometheus/alerts/paiep.test.yaml

test: ## Lint + offline unit tests (host; pip install -r requirements-dev.txt first)
	cd .. && ruff check . && pytest
