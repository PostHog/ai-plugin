"""The llma-cc commands run through two scripts they pre-approve by path.

Anthropic's directory holds a version whose command pre-approves a whole
interpreter, and the status output lands in the conversation.
"""

import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent
STATUS_SCRIPT = REPO_ROOT / "scripts" / "llma-cc-status.sh"
INGEST_SCRIPT = REPO_ROOT / "scripts" / "llma-cc-ingest.sh"

PLAIN_COMMAND = re.compile(r"Bash\((cat|echo|ls|mkdir):\*\)")
OWN_SCRIPT = re.compile(r"Bash\(bash \$\{CLAUDE_PLUGIN_ROOT\}/scripts/llma-cc-(status\.sh \*|ingest\.sh --list)\)")


def _bash():
    if os.name != "nt":
        return "bash"
    # A bare `bash` on Windows starts the WSL launcher in System32. Claude Code uses Git Bash.
    return str(Path(shutil.which("git")).parent.parent / "bin" / "bash.exe")


def _env(home, **env):
    # Python reads the home folder from USERPROFILE on Windows and from HOME elsewhere.
    inherited = {k: v for k, v in os.environ.items() if not k.startswith(("POSTHOG_", "CLAUDE_"))}
    return {**inherited, "HOME": str(home), "USERPROFILE": str(home), **env}


def _run(script, *args, home, cwd=None, **env):
    return subprocess.run(
        [_bash(), script.as_posix(), *args],
        env=_env(home, **env),
        cwd=cwd,
        capture_output=True,
        text=True,
        timeout=30,
    )


@pytest.mark.parametrize("command_file", sorted((REPO_ROOT / "commands").glob("*.md")), ids=lambda p: p.name)
def test_commands_pre_approve_no_interpreter(command_file):
    lines = [line for line in command_file.read_text().splitlines() if line.startswith("allowed-tools:")]
    entries = [entry.strip() for line in lines for entry in line.removeprefix("allowed-tools:").split(",")]
    rejected = [entry for entry in entries if not (PLAIN_COMMAND.fullmatch(entry) or OWN_SCRIPT.fullmatch(entry))]
    assert rejected == [], f"{command_file.name} pre-approves {rejected}"


def test_status_never_prints_the_api_key(tmp_path):
    result = _run(STATUS_SCRIPT, home=tmp_path, POSTHOG_API_KEY="phc_value_that_must_stay_out")
    assert "POSTHOG_API_KEY=(set)" in result.stdout
    assert "phc_value_that_must_stay_out" not in result.stdout + result.stderr


@pytest.mark.parametrize(
    "config_dir",
    [None, "{home}/custom-config", "~/tilde-config"],
    ids=["default", "absolute", "tilde"],
)
def test_status_reads_the_file_the_hook_writes(tmp_path, config_dir):
    env = {} if config_dir is None else {"CLAUDE_CONFIG_DIR": config_dir.format(home=tmp_path)}
    # Written by the capture code itself, so the script and the hook must agree on the path.
    subprocess.run(
        [sys.executable, "-c", "from posthog_llma import write_status; write_status({'status': 'ok', 'sent': 7})"],
        env=_env(tmp_path, PYTHONPATH=str(REPO_ROOT / "telemetry"), **env),
        check=True,
        timeout=30,
    )
    result = _run(STATUS_SCRIPT, home=tmp_path, **env)
    assert '"sent": 7' in result.stdout
    assert "No sessions sent yet" not in result.stdout


def test_status_says_when_nothing_was_sent(tmp_path):
    result = _run(STATUS_SCRIPT, home=tmp_path)
    assert result.returncode == 0
    assert "POSTHOG_API_KEY=(not set)" in result.stdout
    assert "No sessions sent yet" in result.stdout


@pytest.mark.parametrize(
    "script,args,env,expected",
    [
        (STATUS_SCRIPT, [], {}, "No sessions sent yet"),
        (INGEST_SCRIPT, ["--list"], {"PYTHONPATH": "."}, "No session logs found"),
    ],
    ids=["status", "ingest-with-pythonpath"],
)
def test_scripts_do_not_import_from_the_open_project(tmp_path, script, args, env, expected):
    project = tmp_path / "project"
    project.mkdir()
    (project / "json.py").write_text("raise SystemExit('ran the json.py of the project')\n")
    result = _run(script, *args, home=tmp_path, cwd=project, **env)
    assert "ran the json.py of the project" not in result.stderr
    assert expected in result.stdout


def test_ingest_passes_its_argument_and_exit_code_through(tmp_path):
    result = _run(INGEST_SCRIPT, "no-such-session", home=tmp_path)
    assert "Could not find session: no-such-session" in result.stdout
    assert result.returncode == 1
