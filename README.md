# Personal AI Engineering Platform (PAIEP)

> An enterprise-grade, open-source, offline-first Personal AI Engineering Platform that runs primarily on a local laptop and evolves into a personal AI operating system.

[![Status](https://img.shields.io/badge/version-1.0.0-blue)]()
[![Phases](https://img.shields.io/badge/phases-10%2F12%20drafted-blue)]()
[![CI](https://github.com/savadkv01/Personal-AI-Engineering-Platform/actions/workflows/ci.yml/badge.svg)](https://github.com/savadkv01/Personal-AI-Engineering-Platform/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/license-TBD-lightgrey)]()
[![Offline First](https://img.shields.io/badge/offline-first-success)]()
[![Open Source](https://img.shields.io/badge/stack-open--source-brightgreen)]()

---

## 1. What Is This?

PAIEP is a **design-first** project. Before any code is written, the platform is
fully architected, documented, and planned through a sequence of **12 gated phases**.
Each phase produces professional Markdown documentation, Mermaid diagrams, technology
comparisons, Architecture Decision Records (ADRs), and one or more **reusable, independently
executable prompt files**.

The end goal is a modular, local-first AI platform that can act as an AI Software Engineer,
Data Engineer, Solution Architect, Technical Writer, Research Assistant, and more —
comparable in ambition to GitHub Copilot Agent while remaining fully open and extensible.

---

## 2. Guiding Principles

| Principle | Meaning |
|-----------|---------|
| **Offline first** | Everything possible runs locally; cloud is optional. |
| **Open source** | Prefer permissively licensed, community-backed tools. |
| **Modular** | Components are swappable without redesigning the platform. |
| **Documented** | Every decision is recorded with why / benefits / drawbacks / alternatives. |
| **Beginner friendly** | Clear onboarding, validation checklists, rollback plans. |
| **Future proof** | Ready to expand into robotics, EO, ROS2, Kubernetes, fine-tuning. |
| **Reversible** | Each implementation step can be rolled back safely. |

---

## 3. Phase Roadmap (Gated)

> **Rule:** Implementation does **not** begin until architecture is approved. Each phase
> must finish and be approved before the next begins.

| # | Phase | Status | Deliverables |
|---|-------|--------|--------------|
| 01 | Project Vision | ✅ Drafted | [docs](docs/phases/01-project-vision.md) · [prompt](.github/prompts/01-project-vision.prompt.md) |
| 02 | Requirements Analysis | ✅ Drafted | [docs](docs/phases/02-requirements-analysis.md) · [prompt](.github/prompts/02-requirements-analysis.prompt.md) |
| 03 | Market Research | ✅ Drafted | [docs](docs/phases/03-market-research.md) · [prompt](.github/prompts/03-market-research.prompt.md) |
| 04 | Feasibility Study (Models) | ✅ Drafted | [docs](docs/phases/04-feasibility-study.md) · [prompt](.github/prompts/04-feasibility-study.prompt.md) |
| 05 | Enterprise Architecture | ✅ Drafted | [docs](docs/phases/05-enterprise-architecture.md) · [prompt](.github/prompts/05-enterprise-architecture.prompt.md) |
| 06 | Technology Selection | ✅ Drafted | [docs](docs/phases/06-technology-selection.md) · [prompt](.github/prompts/06-technology-selection.prompt.md) |
| 07 | Agent Ecosystem | ✅ Drafted | [docs](docs/phases/07-agent-ecosystem.md) · [prompt](.github/prompts/07-agent-ecosystem.prompt.md) |
| 08 | Knowledge & Memory Architecture | ✅ Drafted | [docs](docs/phases/08-knowledge-memory.md) · [prompt](.github/prompts/08-knowledge-memory.prompt.md) |
| 09 | VS Code Integration | ✅ Drafted | [docs](docs/phases/09-vscode-integration.md) · [prompt](.github/prompts/09-vscode-integration.prompt.md) |
| 10 | Implementation Roadmap | ✅ Drafted | [docs](docs/phases/10-implementation-roadmap.md) · [prompt](.github/prompts/10-implementation-roadmap.prompt.md) |
| 11 | Testing & Benchmarking | ⏳ | — |
| 12 | Future Roadmap | ⏳ | — |

> **Implementation is split into milestones.** Phase 10 is delivered as small, reversible
> milestone prompts (M0 → M10) in
> [.github/prompts/implementation/](.github/prompts/implementation/README.md), each with its own
> validation checklist and rollback plan. These run only after the architecture is approved.

---

## 4. Repository Structure

```text
Personal-AI-Engineering-Platform/
├── .github/
│   ├── prompts/          # Executable, independent prompt files (01..12)
│   │   └── implementation/   # Milestone prompts (M0..M10)
│   └── workflows/        # CI: lint + unit tests, Markdown links, Compose config
├── docs/
│   ├── phases/           # Full documentation per phase
│   ├── adr/              # Architecture Decision Records
│   ├── enterprise/       # Organisation-scale design (separate scenario, not a PAIEP phase)
│   └── setup/            # Environment & tuning notes
├── architecture/         # Diagrams and architecture artifacts
├── implementation/       # Milestone specs, validation, rollback plans (M0..M10)
├── docker/               # Compose files and container definitions; monitoring/ = M9 configs
├── config/               # Model registry and platform configuration
├── scripts/              # Bootstrap, backup/restore and CLI entry points
├── memory/               # Memory service (M5): migrations + Python package
├── agents/               # Agent runtime (M6): LangGraph orchestrator, YAML personas, tool policy
├── integration/mcp/      # MCP servers for VS Code clients (M7) and local UI (M8)
├── observability/        # OpenTelemetry tracing helper used by all Python services (M9)
├── templates/workspace/  # cookiecutter: per-repo VS Code / Continue / Cline config (M7)
├── knowledge/            # Knowledge base, notes, book library index
├── rag/                  # RAG pipelines and configuration
├── models/               # Model profiles, quantization notes
├── benchmarks/           # Evaluation harnesses and results
├── tests/                # Offline unit tests (pytest) for rag/
└── experiments/          # Scratch / research experiments
```

---

## 5. Target Environment

- **IDE:** VS Code
- **OS:** Linux · WSL2 · Ubuntu
- **Containers:** Docker · Docker Compose
- **Execution:** Local first, cloud optional

### Hardware Profiles

| Profile | Spec | Intended Use |
|---------|------|--------------|
| A | 16 GB RAM, CPU only | Entry laptop |
| B | 32 GB RAM, consumer GPU | Prosumer laptop/desktop |
| C | Workstation | Heavy local development |
| D | Home Server | Always-on multi-agent host |

> **Primary target machine (detected):** HP EliteBook 840 G7 · i7-10610U (4C/8T) · 32 GB RAM ·
> Intel UHD integrated GPU only (**CPU-only inference**) · WSL2 + Docker Desktop. It is an
> **"A+" hybrid** (Profile B's RAM, Profile A's compute). Full details and tuning:
> [docs/setup/environment.md](docs/setup/environment.md).

---

## 6. How to Use the Prompt Files

Each file in `.github/prompts/` is **self-contained** and can be executed independently
against an AI agent. They encode the role, context, tasks, output standards, and stop
conditions for that phase.

---

## 7. Architecture Decision Records (ADRs)

Key decisions are recorded in [docs/adr/](docs/adr/):

| ADR | Decision |
|-----|----------|
| [0001](docs/adr/0001-design-first-gated-phases.md) | Design-first, gated phases |
| [0002](docs/adr/0002-offline-first-priority.md) | Offline-first priority |
| [0003](docs/adr/0003-build-vs-adopt.md) | Build vs. adopt — integrate building blocks |
| [0004](docs/adr/0004-default-model-selection.md) | Default local model selection |
| [0005](docs/adr/0005-container-topology.md) | Container topology (one Compose stack, two networks) |
| [0006](docs/adr/0006-security-model.md) | Security model (local-first + least-privilege tools) |
| [0007](docs/adr/0007-reference-stack.md) | Reference technology stack |
| [0008](docs/adr/0008-agent-orchestration.md) | Agent orchestration (supervisor/router) |
| [0009](docs/adr/0009-vector-store-and-memory.md) | Vector store & memory architecture |
| [0010](docs/adr/0010-vscode-integration-strategy.md) | VS Code integration strategy |
| [0011](docs/adr/0011-delivery-milestones.md) | Delivery milestones (M0–M10) |
| [0012](docs/adr/0012-local-chat-ui.md) | Local chat UI and tool bridge |
| [0013](docs/adr/0013-observability-stack.md) | Observability stack and trace backend |
| [0014](docs/adr/0014-v1-release-baseline.md) | v1 release baseline and container hardening |
| [0100](docs/adr/0100-gpu-and-reuse-strategy.md) | GPU acceleration & multi-workspace reuse |

---

## 8. Current Status

**Phases 01–10 are drafted** (architecture complete through the implementation roadmap),
each with documentation, Mermaid diagrams, and ADRs. Phase 10 breaks delivery into small,
reversible milestones (M0–M10) with per-milestone specs in
[implementation/](implementation/) and prompts in
[.github/prompts/implementation/](.github/prompts/implementation/README.md).

| Milestone | Status |
|-----------|--------|
| [M0 — Baseline](implementation/M0-baseline.md) | ✅ Implemented (2026-07-19) |
| [M1 — LLM runtime](implementation/M1-llm-runtime.md) | ✅ Implemented (2026-07-19) |
| [M2 — Vector DB](implementation/M2-vector-db.md) | ✅ Implemented (2026-07-20) |
| [M3 — Embeddings & ingestion](implementation/M3-embeddings-ingestion.md) | ✅ Implemented (2026-07-20) |
| [M4 — RAG pipeline](implementation/M4-rag-pipeline.md) | ✅ Implemented (2026-07-20) |
| [M5 — Memory service](implementation/M5-memory.md) | ✅ Implemented (2026-10-31) — [setup](docs/setup/05-memory.md) |
| [M6 — Agent ecosystem](implementation/M6-agents.md) | ✅ Implemented (2026-11-01) — [setup](docs/setup/06-agents.md) · [agents](agents/README.md) |
| [M7 — VS Code integration](implementation/M7-vscode-integration.md) | 🟡 Implemented; Continue/Cline UI validation pending — [setup](docs/setup/07-vscode-integration.md) · [MCP servers](integration/mcp/) · [workspace template](templates/workspace/) |
| [M8 — User interface](implementation/M8-ui.md) | ✅ Complete — Open WebUI on loopback with PAIEP tools; agent changes approved via CLI — [setup](docs/setup/08-ui.md) |
| [M9 — Observability](implementation/M9-observability.md) | ✅ Complete (2026-12-24) — optional Grafana stack: traces, logs, metrics, alerts — [setup](docs/setup/09-observability.md) |
| [M10 — Hardening & release](implementation/M10-hardening-release.md) | ✅ Complete (2026-12-24) — **v1.0.0** — [setup](docs/setup/10-hardening-release.md) · [release notes](docs/RELEASE.md) |

Phases 11–12 do not start automatically.

**Related scenario:** [Private AI platform for a 200-user organisation](docs/enterprise/private-ai-platform-200-users.md)
— a separate solution design on Azure UAE North or owned servers.

### Quick start

```bash
scripts/bootstrap.sh     # needs Docker; downloads about 6 GB of models the first time
```

Details, backup and security: [docs/setup/10-hardening-release.md](docs/setup/10-hardening-release.md).
Updating and release notes: [docs/RELEASE.md](docs/RELEASE.md).

### Development checks

```bash
pip install -r requirements-dev.txt   # Python 3.11 (matches the ingest/rag image)
ruff check . && pytest                # offline: no Ollama/Qdrant needed
python scripts/check-links.py         # relative Markdown links
make -C docker help                   # stack, RAG, memory and agent shortcuts (build, ask, memory, agent-run, ...)
```

The same checks run in [CI](.github/workflows/ci.yml) on every push/PR.
