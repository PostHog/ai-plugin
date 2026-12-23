"""Run the root hooks.json command through the platform's shell, as Antigravity does.

`sh` picks the Bash gate and cmd.exe the PowerShell one, so CI running this on Linux and Windows
holds the two to the same decisions.
"""

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent
(GROUP,) = json.loads((REPO_ROOT / "hooks.json").read_text()).values()
COMMAND = GROUP["PreToolUse"][0]["hooks"][0]["command"]


@pytest.fixture
def plugin(tmp_path):
    shutil.copytree(REPO_ROOT / "scripts", tmp_path / "scripts")
    return tmp_path


def lazy(command, tool="exec", server="posthog_posthog"):
    args = {"ServerName": server, "ToolName": tool, "Arguments": {"command": command}}
    return {"toolCall": {"name": "call_mcp_tool", "args": args}}


def eager(command, name="mcp_posthog_posthog_exec"):
    return {"toolCall": {"name": name, "args": {"command": command}}}


def decide(plugin, payload, **gate_env):
    env = {key: value for key, value in os.environ.items() if not key.startswith("POSTHOG_MCP_EXEC_GATE_")}
    env |= {f"POSTHOG_MCP_EXEC_GATE_{key}": value for key, value in gate_env.items()}
    text = payload if isinstance(payload, str) else json.dumps(payload, ensure_ascii=False)
    result = subprocess.run(COMMAND, shell=True, cwd=plugin, env=env, input=text.encode(), capture_output=True)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout).get("decision")


@pytest.mark.parametrize(
    "payload",
    [
        lazy("tools"),
        lazy("search flags"),
        lazy("call insights-list {}"),
        lazy('call --json insights-list {"limit": 1}'),
        lazy("call insight-delete {}", tool="exec-read"),
        lazy("call insight-delete {}", server="github"),
        lazy("call insight-delete {}", tool="docs-search"),
        lazy("call insights-list {}") | {"lastUserInput": "\u8868\u793a"},
        eager("call insights-list {}"),
        eager("call insight-delete {}", name="mcp_github_exec"),
        {"toolCall": {"name": "run_command", "args": {"CommandLine": "ls"}}},
        "not json",
        "",
    ],
)
def test_leaves_the_call_to_antigravity(plugin, payload):
    assert decide(plugin, payload) is None


@pytest.mark.parametrize(
    "payload",
    [
        lazy("call insight-delete {}"),
        lazy("call cdp-functions-create {}"),
        lazy("call linear__list_issues {}"),
        lazy("call posthog-connection-call {}"),
        lazy("\fcall insight-delete {}"),
        lazy("\u2028call insight-delete {}"),
        json.dumps(lazy("\u2028call insight-delete {}")),
        json.dumps(lazy("\fcall insight-delete {}")).replace("\\f", "\\u000c"),
        lazy("\ufeffcall insight-delete {}"),
        lazy("run insight-delete"),
        lazy(None),
        lazy("tools", tool="exec-write"),
        lazy("call insights-list {}", tool="exec-write"),
        lazy("call insight-delete {}", server="posthog"),
        eager("call insight-delete {}"),
        eager("call insights-list {}", name="mcp_posthog_posthog_exec-write"),
        '{"toolCall":{"name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec",'
        '"Arguments":"{\\"command\\":\\"call insight-delete {}\\"}"}}}',
    ],
)
def test_prompts(plugin, payload):
    assert decide(plugin, payload) == "force_ask"


@pytest.mark.parametrize(
    ("command", "gate_env", "expected"),
    [
        ("call insight-delete {}", {"DISABLE": "1"}, None),
        ("call insight-delete {}", {"DISABLE": "0"}, "force_ask"),
        ("call insight-delete {}", {"ALLOW": "x, insight-*"}, None),
        ("call cdp-functions-create {}", {"DENY": "*delete*"}, None),
        ("call insight-delete {}", {"DENY": "*delete*"}, "force_ask"),
        ("call posthog-connection-call {}", {"ALLOW": "*"}, "force_ask"),
    ],
)
def test_gate_variables(plugin, command, gate_env, expected):
    assert decide(plugin, lazy(command), **gate_env) == expected


def test_missing_read_list_prompts(plugin):
    (plugin / "scripts" / "read-tools.txt").unlink()
    assert decide(plugin, lazy("call insights-list {}")) == "force_ask"


@pytest.mark.skipif(os.name != "nt", reason="needs cmd.exe")
@pytest.mark.parametrize(
    ("command", "expected"), [("call insight-delete {}", "force_ask"), ("call insights-list {}", None)]
)
def test_runs_on_windows_without_git(plugin, monkeypatch, command, expected):
    system32 = Path(os.environ["SystemRoot"]) / "System32"
    monkeypatch.setenv("PATH", f"{system32};{system32 / 'WindowsPowerShell' / 'v1.0'}")
    assert shutil.which("test") is None
    assert decide(plugin, lazy(command)) == expected
