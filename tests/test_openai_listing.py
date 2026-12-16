import json
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent
LISTING = REPO_ROOT / "openai-listing"
BUILD = REPO_ROOT / "scripts" / "build-openai-listing.py"


def build(source, out):
    return subprocess.run(
        [sys.executable, str(BUILD), "--source", str(source), "--out", str(out)],
        capture_output=True,
        text=True,
    )


@pytest.fixture
def listing(tmp_path):
    copy = tmp_path / "listing"
    shutil.copytree(LISTING, copy)
    return copy


def edit_manifest(root, change):
    path = root / ".codex-plugin" / "plugin.json"
    manifest = json.loads(path.read_text())
    change(manifest)
    path.write_text(json.dumps(manifest))


def edit_skill(root, old, new):
    path = root / "skills" / "setup" / "SKILL.md"
    path.write_text(path.read_text().replace(old, new, 1))


def test_zip_has_every_listing_file_except_ds_store(listing, tmp_path):
    (listing / ".DS_Store").write_text("")
    (listing / "skills" / ".DS_Store").write_text("")
    out = tmp_path / "out"

    result = build(listing, out)

    assert result.returncode == 0, result.stderr
    version = json.loads((LISTING / ".codex-plugin" / "plugin.json").read_text())["version"]
    with zipfile.ZipFile(out / f"posthog-{version}.zip") as archive:
        files = {name for name in archive.namelist() if not name.endswith("/")}
    expected = {p.relative_to(LISTING).as_posix() for p in LISTING.rglob("*") if p.is_file() and p.name != ".DS_Store"}
    assert files == expected
    assert {".mcp.json", ".codex-plugin/plugin.json", "skills/setup/SKILL.md"} <= files


def long_description(root):
    edit_skill(root, "description: ", "description: " + "x" * 1025)


def hidden_skill(root):
    hidden = root / "skills" / ".draft"
    shutil.copytree(root / "skills" / "setup", hidden)


def agent_without_display_name(root):
    path = root / "skills" / "setup" / "agents" / "openai.yaml"
    path.write_text("\n".join(line for line in path.read_text().splitlines() if "display_name" not in line) + "\n")


def set_interface(field, value):
    return lambda root: edit_manifest(root, lambda m: m["interface"].__setitem__(field, value))


FAULTS = {
    "app_json_file": (lambda root: (root / ".app.json").write_text("{}"), "app_configuration_excluded"),
    "apps_entry": (lambda root: edit_manifest(root, lambda m: m.__setitem__("apps", "./.app.json")), "app_configuration_excluded"),
    "extension_apps_entry": (
        lambda root: edit_manifest(root, lambda m: m["extensions"]["com.openai"].__setitem__("apps", {})),
        "app_configuration_excluded",
    ),
    "renamed": (lambda root: edit_manifest(root, lambda m: m.__setitem__("name", "posthog-test")), "plugin_name_mismatch"),
    "display_name_missing": (set_interface("displayName", ""), "interface.displayName is missing"),
    "short_description_too_long": (set_interface("shortDescription", "x" * 31), "interface.shortDescription"),
    "unknown_category": (set_interface("category", "Analytics"), "interface.category"),
    "four_prompts": (set_interface("defaultPrompt", ["a", "b", "c", "d"]), "interface.defaultPrompt"),
    "prompt_with_mention": (set_interface("defaultPrompt", ["Ask @PostHog for my flags"]), "interface.defaultPrompt"),
    "http_support_url": (set_interface("supportURL", "http://posthog.com/support"), "interface.supportURL"),
    "brand_color_not_hex": (set_interface("brandColor", "black"), "interface.brandColor must be a six-digit hex color"),
    "brand_color_unreadable_on_white": (set_interface("brandColor", "#FAFAFA"), "interface.brandColor needs 2:1 contrast"),
    "missing_logo": (set_interface("logo", "./assets/missing.svg"), "interface.logo"),
    "missing_mcp_file": (lambda root: (root / ".mcp.json").unlink(), "mcpServers"),
    "missing_skills_folder": (lambda root: shutil.rmtree(root / "skills"), "plugin_skills_directory_missing"),
    "skill_without_name": (lambda root: edit_skill(root, "name: setup", "title: setup"), "needs name and description"),
    "onboarding_skill_not_included": (
        lambda root: edit_manifest(
            root, lambda m: m["extensions"]["com.openai"].__setitem__("onboardingSkill", "./skills/get-started/SKILL.md")
        ),
        "onboardingSkill",
    ),
    "skill_without_skill_md": (lambda root: (root / "skills" / "setup" / "SKILL.md").unlink(), "skill_manifest_missing"),
    "skill_description_too_long": (long_description, "skill_description_too_long"),
    "hidden_skill_directory": (hidden_skill, "skill_directory_hidden"),
    "agent_yaml_without_display_name": (agent_without_display_name, "skill_agent_display_name_missing"),
}


@pytest.mark.parametrize("fault", FAULTS.values(), ids=FAULTS.keys())
def test_build_refuses_a_listing_openai_would_reject(listing, tmp_path, fault):
    break_listing, expected_error = fault
    break_listing(listing)

    result = build(listing, tmp_path / "out")

    assert result.returncode == 1
    assert expected_error in result.stderr
    assert not (tmp_path / "out").exists()
