"""Resolve Claude Code storage paths from its environment."""

import os
import re
from pathlib import Path


def claude_config_dir() -> Path:
    configured = os.environ.get("CLAUDE_CONFIG_DIR")
    if configured:
        return Path(os.path.expanduser(configured))
    return Path.home() / ".claude"


def claude_projects_dir() -> Path:
    return claude_config_dir() / "projects"


def claude_project_dir(cwd: str) -> Path:
    projects = claude_projects_dir()
    override = os.environ.get("CLAUDE_CODE_PROJECT_DIR_NAME", "")
    if (
        os.environ.get("CLAUDE_CONFIG_DIR")
        and re.fullmatch(r"[a-zA-Z0-9_-]{1,64}", override)
        and not re.fullmatch(r"CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9]", override, re.IGNORECASE)
    ):
        return projects / override
    return projects / cwd.replace("/", "-")
