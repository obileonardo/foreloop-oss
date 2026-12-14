#!/usr/bin/python3
"""Record one explicitly authorized summary turn without recording private provider metadata."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

proof = Path(__file__).resolve().parent
codex = shutil.which("codex")
if not codex:
    sys.exit("The installed Codex CLI was not found on the review app's PATH.")
args = sys.argv[1:]
if args == ["login", "status"]:
    os.execv(codex, [codex, *args])
if not args or args[0] != "exec":
    sys.exit(64)

with (proof / "exec-attempts.txt").open("a") as counter:
    counter.write("exec\n")
request = sys.stdin.buffer.read(16_385)
expected = (proof / "expected-request.txt").read_bytes()
flags = ("--json", "--ephemeral", "--ignore-user-config", "--ignore-rules", "read-only",
         'forced_login_method="chatgpt"', 'approval_policy="never"', 'web_search="disabled"',
         "mcp_servers={}", "shell_tool", "computer_use", "plugins")
if (request != expected or args[-1] != "-" or not all(flag in args for flag in flags)
        or any(key in os.environ for key in ("OPENAI_API_KEY", "CODEX_API_KEY"))):
    (proof / "provider-receipt.json").write_text('{"status":"preflight declined","requests":0}\n')
    sys.exit(65)
try:
    (proof / "one-authorized-turn").mkdir()
except FileExistsError:
    sys.exit(66)

receipt = {"source": "installed Codex CLI", "auth": "ChatGPT plan",
           "requests": 1, "request_bytes": len(request), "request_sha256": hashlib.sha256(request).hexdigest(),
           "turns_started": 0, "turns_completed": 0, "agent_messages": 0, "tool_calls": 0}
try:
    result = subprocess.run([codex, *args], input=request, stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL, timeout=84, check=False)
    receipt["exit_code"] = result.returncode
    for line in result.stdout.splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event.get("type") == "turn.started":
            receipt["turns_started"] += 1
        if event.get("type") == "turn.completed":
            receipt["turns_completed"] += 1
            receipt["usage"] = {k: v for k, v in (event.get("usage") or {}).items()
                                if k in ("input_tokens", "cached_input_tokens", "output_tokens") and type(v) is int}
        if event.get("type") == "item.completed":
            item = event.get("item") or {}
            if item.get("type") == "agent_message":
                receipt["agent_messages"] += 1
            elif item.get("type") in ("command_execution", "mcp_tool_call", "web_search", "file_change"):
                receipt["tool_calls"] += 1
    sys.stdout.buffer.write(result.stdout)
    sys.stdout.buffer.flush()
    status = result.returncode
except subprocess.TimeoutExpired:
    receipt["status"] = "timed out"
    status = 124
finally:
    (proof / "provider-receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
sys.exit(status)
