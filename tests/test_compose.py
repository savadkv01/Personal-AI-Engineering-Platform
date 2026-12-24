"""Security invariants of the Compose stack (M10, ADR 0014). Parses YAML only; no Docker needed."""
from __future__ import annotations

import re
from pathlib import Path

import pytest
import yaml

DOCKER = Path(__file__).resolve().parents[1] / "docker"
SERVICES = yaml.safe_load((DOCKER / "docker-compose.yml").read_text(encoding="utf-8"))["services"]
RUNS_AS_ROOT = {"volume-init"}            # one-shot chown: no network, two capabilities
NON_ROOT_IMAGE = {"otel-collector", "tempo", "loki", "prometheus", "grafana"}   # USER set in the image
PUBLISHED = {"ping", "gateway", "ollama", "ui", "grafana"}
SECRET = re.compile(r"\$\{(\w*(?:TOKEN|PASSWORD|SECRET|API_KEY)\w*)(:?[-?])?([^}]*)\}")


@pytest.mark.parametrize("name", SERVICES)
def test_container_is_hardened(name):
    svc = SERVICES[name]
    assert svc["cap_drop"] == ["ALL"]
    assert "no-new-privileges:true" in svc["security_opt"]
    assert svc["read_only"] is True
    assert svc["pids_limit"] and svc["mem_limit"]
    assert not svc.get("privileged")
    assert not any("docker.sock" in str(v) for v in svc.get("volumes", []))
    if name in RUNS_AS_ROOT:
        assert svc["network_mode"] == "none"
    else:
        assert "cap_add" not in svc
        assert name in NON_ROOT_IMAGE or not str(svc["user"]).startswith("0")


def test_only_intended_services_are_published_and_only_on_loopback():
    assert {n for n, s in SERVICES.items() if s.get("ports")} == PUBLISHED
    debug = yaml.safe_load((DOCKER / "docker-compose.debug.yml").read_text(encoding="utf-8"))["services"]
    for svc in [*SERVICES.values(), *debug.values()]:
        for port in svc.get("ports", []):
            assert port.startswith("${BIND_HOST:-127.0.0.1}:")


def test_secrets_have_no_default_value():
    text = (DOCKER / "docker-compose.yml").read_text(encoding="utf-8")
    refs = SECRET.findall(text)
    required = {"GATEWAY_TOKEN", "POSTGRES_PASSWORD", "WEBUI_SECRET_KEY", "MCP_UI_API_KEY"}
    assert required <= {r[0] for r in refs}
    for name, op, default in refs:
        assert op == ":?" or (op == ":-" and not default), f"{name} has a default"
    for line in (DOCKER / ".env.example").read_text(encoding="utf-8").splitlines():
        if re.match(r"\w*(TOKEN|PASSWORD|SECRET_KEY|API_KEY)=", line):
            assert line.endswith("="), f"placeholder secret in .env.example: {line}"


def test_images_are_pinned():
    for name, svc in SERVICES.items():
        image = svc["image"]
        if image.startswith("${COMPOSE_PROJECT_NAME"):
            continue                       # built locally
        tag = image.rstrip("}").rsplit(":", 1)[-1]
        assert re.search(r"\d+\.\d+", tag), f"{name}: {image}"
