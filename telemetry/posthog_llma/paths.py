"""Resolve Claude Code storage paths from its environment."""

import os
from pathlib import Path


def claude_config_dir() -> Path:
    configured = os.environ.get("CLAUDE_CONFIG_DIR")
    if configured:
        return Path(os.path.expanduser(configured))
    return Path.home() / ".claude"


def claude_projects_dir() -> Path:
    project_dir_name = os.environ.get("CLAUDE_CODE_PROJECT_DIR_NAME") or "projects"
    return claude_config_dir() / project_dir_name
