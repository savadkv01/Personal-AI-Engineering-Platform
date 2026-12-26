#!/usr/bin/env python3
"""Check that the chat model's tool requests arrive as real tool calls (Open WebUI, Continue). [M10]

A changed Ollama version or chat template can turn them into plain text without any error. Sends
the same request through the gateway a few times, streaming like the clients do, then checks that
the model answers from the tool result. Takes a few minutes on a CPU.

  make -C docker tool-check

It needs the gateway address and token, so it runs inside the `agents` container (see the Makefile).
"""
from __future__ import annotations

import json
import os
import sys
import urllib.request

RUNS = 3
MODEL = os.environ.get("CHAT_MODEL", "qwen2.5-coder:7b")
QUESTION = "Search the knowledge base: which port does the demo service use?"
RESULT = "[1] demo.md: The demo service listens on port 4711 and is started by the operator."
TOOLS = [{"type": "function", "function": {
    "name": "rag_search", "description": "Search the knowledge base. Returns numbered passages.",
    "parameters": {"type": "object", "properties": {"query": {"type": "string"}}, "required": ["query"]}}}]


def chat(messages: list[dict]) -> tuple[list[dict], str]:
    body = {"model": MODEL, "messages": messages, "tools": TOOLS, "stream": True, "max_tokens": 200}
    req = urllib.request.Request(
        os.environ["ROUTER_BASE_URL"] + "/chat/completions", data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json",
                 "Authorization": "Bearer " + os.environ["GATEWAY_TOKEN"]})
    calls, text = [], ""
    with urllib.request.urlopen(req, timeout=1800) as resp:
        for raw in resp:
            line = raw.decode().strip()
            if line.startswith("data: {"):
                for choice in json.loads(line[6:])["choices"]:
                    calls += choice["delta"].get("tool_calls") or []
                    text += choice["delta"].get("content") or ""
    return calls, text


def main() -> int:
    user = {"role": "user", "content": QUESTION}
    failures = 0
    for i in range(1, RUNS + 1):
        calls, text = chat([user])
        ok = bool(calls) and calls[0]["function"]["name"] == "rag_search"
        detail = "" if ok else f": got text {text[:120]!r}"
        print(f"[{'PASS' if ok else 'FAIL'}] tool call {i}/{RUNS}{detail}")
        failures += not ok
    call = {"id": "call_1", "type": "function",
            "function": {"name": "rag_search", "arguments": json.dumps({"query": "demo service port"})}}
    calls, text = chat([user, {"role": "assistant", "content": "", "tool_calls": [call]},
                        {"role": "tool", "tool_call_id": "call_1", "content": RESULT}])
    ok = not calls and "4711" in text and '"arguments"' not in text and "<tool" not in text
    print(f"[{'PASS' if ok else 'FAIL'}] answer from the tool result: {text[:160]!r}")
    return 1 if failures or not ok else 0


if __name__ == "__main__":
    sys.exit(main())
