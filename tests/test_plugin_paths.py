"""Every path a manifest hands to Claude Code must resolve to a real file.

Manifests reference scripts through `${CLAUDE_PLUGIN_ROOT}`, which differs per
plugin, and `claude plugin validate` checks manifest schema only. Moving a file
without updating a manifest is therefore silent until a session ends.
"""

import json
import re
from xml.etree import ElementTree
from pathlib import Path

import pytest

REPO_ROOT = Path(__file__).resolve().parent.parent
PLUGIN_ROOT_REF = re.compile(r"\$\{CLAUDE_PLUGIN_ROOT(?::-\$PLUGIN_ROOT)?\}(/[^\"'\s]+)")

# Every directory Claude Code can install on its own, and so every root that
# `${CLAUDE_PLUGIN_ROOT}` can expand to.
PLUGIN_ROOTS = [("posthog", REPO_ROOT), ("posthog-telemetry", REPO_ROOT / "telemetry")]


def _hooks_files(plugin_root):
    # Claude Code loads hooks/hooks.json and merges in whatever the manifest's `hooks` names.
    declared = json.loads((plugin_root / ".claude-plugin" / "plugin.json").read_text()).get("hooks", [])
    paths = [declared] if isinstance(declared, str) else declared
    candidates = [plugin_root / "hooks" / "hooks.json"] + [plugin_root / path for path in paths]
    return [path for path in candidates if path.is_file()]


def _hook_commands(hooks_file):
    for entries in json.loads(hooks_file.read_text())["hooks"].values():
        for entry in entries:
            for hook in entry.get("hooks", []):
                if "command" in hook:
                    yield hook["command"]


@pytest.mark.parametrize("name,plugin_root", PLUGIN_ROOTS, ids=[n for n, _ in PLUGIN_ROOTS])
def test_plugin_manifest_is_present(name, plugin_root):
    manifest = plugin_root / ".claude-plugin" / "plugin.json"
    assert manifest.is_file()
    assert json.loads(manifest.read_text())["name"] == name


@pytest.mark.parametrize("name,plugin_root", PLUGIN_ROOTS, ids=[n for n, _ in PLUGIN_ROOTS])
def test_hook_commands_resolve(name, plugin_root):
    hooks_files = _hooks_files(plugin_root)
    if not hooks_files:
        pytest.skip(f"{name} ships no hooks")

    for hooks_file in hooks_files:
        referenced = [
            (command, match)
            for command in _hook_commands(hooks_file)
            for match in PLUGIN_ROOT_REF.findall(command)
        ]
        assert referenced, f"{hooks_file} references no script"

        for command, relative in referenced:
            target = plugin_root / relative.lstrip("/")
            assert target.is_file(), f"{hooks_file}: {command} points at missing {target}"


@pytest.mark.parametrize("name,plugin_root", PLUGIN_ROOTS, ids=[n for n, _ in PLUGIN_ROOTS])
def test_hook_commands_quote_plugin_root(name, plugin_root):
    # Claude Code runs hook commands through a shell, so an unquoted path splits on a space in the plugin root.
    hooks_files = _hooks_files(plugin_root)
    if not hooks_files:
        pytest.skip(f"{name} ships no hooks")

    for hooks_file in hooks_files:
        for command in _hook_commands(hooks_file):
            for match in PLUGIN_ROOT_REF.finditer(command):
                quoted = command[match.start() - 1 : match.start()] == '"' and command[match.end() : match.end() + 1] == '"'
                assert quoted, f"{hooks_file}: {command} leaves {match.group(0)} unquoted"


HOOK_EVENTS_CLAUDE_CODE_2_1_75_ACCEPTS = {
    "PreToolUse",
    "PostToolUse",
    "PostToolUseFailure",
    "Notification",
    "UserPromptSubmit",
    "SessionStart",
    "SessionEnd",
    "Stop",
    "SubagentStart",
    "SubagentStop",
    "PreCompact",
    "PermissionRequest",
    "Setup",
    "TeammateIdle",
    "TaskCompleted",
    "Elicitation",
    "ElicitationResult",
    "ConfigChange",
    "WorktreeCreate",
    "WorktreeRemove",
    "InstructionsLoaded",
}


@pytest.mark.parametrize("name,plugin_root", PLUGIN_ROOTS, ids=[n for n, _ in PLUGIN_ROOTS])
def test_default_hooks_load_on_old_clients(name, plugin_root):
    hooks_file = plugin_root / "hooks" / "hooks.json"
    if not hooks_file.is_file():
        pytest.skip(f"{name} ships no hooks.json")

    rejected = set(json.loads(hooks_file.read_text())["hooks"]) - HOOK_EVENTS_CLAUDE_CODE_2_1_75_ACCEPTS
    assert not rejected, (
        f"{hooks_file}: {sorted(rejected)} makes Claude Code 2.1.75 drop every hook in the file, "
        "including the exec write gate. Declare newer events in a separate file named by the manifest's `hooks`."
    )


@pytest.mark.parametrize(
    "command_file",
    sorted((REPO_ROOT / "commands").glob("*.md")) + sorted((REPO_ROOT / "commands").glob("*.toml")),
    ids=lambda p: p.name,
)
def test_command_files_resolve(command_file):
    # Commands ship with the root plugin only, so their root is the repository.
    for relative in PLUGIN_ROOT_REF.findall(command_file.read_text()):
        target = REPO_ROOT / relative.lstrip("/")
        assert target.is_file(), f"{command_file}: points at missing {target}"


MARKETPLACE_ENTRY_KEYS_CLAUDE_CODE_2_1_75_ACCEPTS = {
    "name",
    "source",
    "description",
    "version",
    "author",
    "homepage",
    "repository",
    "license",
    "category",
    "keywords",
}


def test_marketplace_entries_load_on_old_clients_and_point_at_plugins():
    marketplace = json.loads((REPO_ROOT / ".claude-plugin" / "marketplace.json").read_text())
    for entry in marketplace["plugins"]:
        rejected_keys = set(entry) - MARKETPLACE_ENTRY_KEYS_CLAUDE_CODE_2_1_75_ACCEPTS
        assert not rejected_keys, (
            f"{entry['name']}: {sorted(rejected_keys)} makes `claude plugin marketplace add` fail "
            "on Claude Code 2.1.75 and older, which reject the whole marketplace with "
            "`Invalid schema: Unrecognized key`"
        )
        source = entry["source"]
        assert isinstance(source, str), f"{entry['name']}: only local sources are checked here"
        manifest = (REPO_ROOT / source) / ".claude-plugin" / "plugin.json"
        assert manifest.is_file(), f"{entry['name']}: source {source} has no plugin manifest"
        assert json.loads(manifest.read_text())["name"] == entry["name"]


def test_marketplace_versions_match_manifests():
    marketplace = json.loads((REPO_ROOT / ".claude-plugin" / "marketplace.json").read_text())
    for entry in marketplace["plugins"]:
        manifest = json.loads(((REPO_ROOT / entry["source"]) / ".claude-plugin" / "plugin.json").read_text())
        assert entry["version"] == manifest["version"], (
            f"{entry['name']}: marketplace says {entry['version']}, manifest says {manifest['version']}. "
            "An install pins the version, so a stale entry never reaches existing users."
        )


# The posthog plugin's manifest for each other client. The daily sync bumps them with Claude Code's.
CLIENT_MANIFESTS = [
    ".cursor-plugin/plugin.json",
    ".codex-plugin/plugin.json",
    ".antigravity-plugin/plugin.json",
    "gemini-extension.json",
]


@pytest.mark.parametrize("manifest", CLIENT_MANIFESTS)
def test_client_manifest_version_matches_claude_code(manifest):
    expected = json.loads((REPO_ROOT / ".claude-plugin" / "plugin.json").read_text())["version"]
    assert json.loads((REPO_ROOT / manifest).read_text()).get("version") == expected, (
        f"{manifest}: add it to CLIENTS in scripts/bump-plugin-versions.sh"
    )


def _non_empty_string(value):
    return isinstance(value, str) and value.strip() != ""


def _author(value):
    if isinstance(value, dict):
        url = value.get("url", "https://")
        return _non_empty_string(value.get("name")) and isinstance(url, str) and url.startswith("https://")
    return _non_empty_string(value)


# Antigravity's Marketplace lists a plugin only with all of these. `agy plugin validate` checks only some.
ANTIGRAVITY_MARKETPLACE_FIELDS = {
    "name": lambda value: isinstance(value, str) and re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", value),
    "displayName": _non_empty_string,
    "description": _non_empty_string,
    "version": lambda value: isinstance(value, str) and re.fullmatch(r"\d+\.\d+\.\d+", value),
    "logo": _non_empty_string,
    "suggestedPrompts": lambda value: isinstance(value, list) and 1 <= len(value) <= 3 and all(map(_non_empty_string, value)),
    "author": _author,
}


def test_antigravity_manifest_has_every_marketplace_field():
    manifest = json.loads((REPO_ROOT / ".antigravity-plugin" / "plugin.json").read_text())
    invalid = [field for field, valid in ANTIGRAVITY_MARKETPLACE_FIELDS.items() if not valid(manifest.get(field))]
    assert invalid == [], f"missing or invalid for the Antigravity Marketplace: {invalid}"


# The consumer value every client sends. The MCP server keys `learn` on it.
CONSUMER_HEADERS = {"x-posthog-mcp-consumer": "plugin-learn"}

# Claude Code keys a saved MCP sign-in on the server's type, expanded URL and static headers.
# The URL still expands to the original cloud endpoint when POSTHOG_MCP_URL is unset. The consumer
# value comes from `headersHelper`, which is not part of that key and overrides the static header.
CLAUDE_CODE_SIGN_IN_FIELDS = """      "type": "http",
      "url": "${POSTHOG_MCP_URL:-https://mcp.posthog.com/mcp}",
      "headers": {
        "x-posthog-mcp-consumer": "plugin"
      }"""


def _claude_code_server():
    return json.loads((REPO_ROOT / ".mcp.json").read_text())["mcpServers"]["posthog"]


def _claude_code_default_url():
    # These clients cannot use Claude Code's fallback syntax; compare their literal URL to its default.
    match = re.fullmatch(r"\$\{POSTHOG_MCP_URL:-([^}]+)\}", _claude_code_server()["url"])
    assert match, "Claude Code must support POSTHOG_MCP_URL with a cloud default"
    return match.group(1)


def test_claude_code_sign_in_fields_are_unchanged():
    assert CLAUDE_CODE_SIGN_IN_FIELDS in (REPO_ROOT / ".mcp.json").read_text(), (
        ".mcp.json changed the type, default URL or static headers that preserve existing Claude Code "
        "sign-ins; change the header through headersHelper instead."
    )


def test_claude_code_headers_file_carries_the_consumer_value():
    # `headersHelper` prints this file. tests/test_claude_code_plugin.py runs the helper with the real CLI.
    assert json.loads((REPO_ROOT / "claude-code-headers.json").read_text()) == CONSUMER_HEADERS


def test_antigravity_mcp_server_matches_claude_code():
    # Antigravity reads mcp_config.json and names the URL field serverUrl, so it is a second copy of .mcp.json.
    antigravity = json.loads((REPO_ROOT / "mcp_config.json").read_text())["mcpServers"]["posthog"]
    assert (antigravity["serverUrl"], antigravity["headers"]) == (_claude_code_default_url(), CONSUMER_HEADERS)


def test_cursor_mcp_server_matches_claude_code():
    cursor = json.loads((REPO_ROOT / "mcp.json").read_text())["mcpServers"]["posthog"]
    assert (cursor["url"], cursor["headers"]) == (_claude_code_default_url(), CONSUMER_HEADERS)


def test_cursor_mcp_server_is_hosted():
    # Grok Bot only connects to MCP servers placed on Cursor's hosted side; without it the plugin installs but never offers sign-in.
    cursor = json.loads((REPO_ROOT / "mcp.json").read_text())["mcpServers"]["posthog"]
    assert cursor.get("placement") == "server"


def test_codex_mcp_server_matches_claude_code():
    # Codex reads codex-mcp.json, a copy of .mcp.json plus the approval mode its exec gate relies on.
    # Codex's server config only reads `http_headers`; it silently drops `headers`.
    # `render-ui` only tells the host to mount a view, and the exec gate never sees it, so it skips the prompt.
    codex = json.loads((REPO_ROOT / "codex-mcp.json").read_text())["mcpServers"]["posthog"]
    expected = {k: v for k, v in _claude_code_server().items() if k not in ("headers", "headersHelper")}
    expected |= {
        "url": _claude_code_default_url(),
        "http_headers": CONSUMER_HEADERS,
        "default_tools_approval_mode": "prompt",
        "tools": {"render-ui": {"approval_mode": "approve"}},
    }
    assert codex == expected


def test_gemini_mcp_server_sends_the_consumer_value():
    args = json.loads((REPO_ROOT / "gemini-extension.json").read_text())["mcpServers"]["posthog"]["args"]
    ((name, value),) = CONSUMER_HEADERS.items()
    assert args[args.index("--header") + 1] == f"{name}:{value}"


def test_gemini_mcp_server_supports_the_same_url_override_as_claude_code():
    args = json.loads((REPO_ROOT / "gemini-extension.json").read_text())["mcpServers"]["posthog"]["args"]
    assert args[1] == _claude_code_server()["url"]


# Cursor runs hooks/hooks.json, but the gate never matches its `MCP:exec` tool name, Cursor does not
# enforce the gate's "ask", and the session hook parses Claude Code transcripts, so Cursor gets none.
def test_cursor_gets_no_claude_code_hooks():
    manifest = json.loads((REPO_ROOT / ".cursor-plugin" / "plugin.json").read_text())
    assert json.loads((REPO_ROOT / manifest["hooks"]).read_text())["hooks"] == {}


def test_codex_gets_only_its_exec_gate():
    manifest = json.loads((REPO_ROOT / ".codex-plugin" / "plugin.json").read_text())
    hooks_file = REPO_ROOT / manifest["hooks"]
    assert list(json.loads(hooks_file.read_text())["hooks"]) == ["PermissionRequest"]
    assert list(_hook_commands(hooks_file)) == ['"${PLUGIN_ROOT}/scripts/codex-gate-exec-write.sh"']
    assert (REPO_ROOT / "scripts" / "codex-gate-exec-write.sh").is_file()


# Antigravity runs the root hooks.json from the plugin root. Its docs name scripts/ as the place for hook
# scripts in a Marketplace bundle, and don't say other directories, such as hooks/, are packaged. The gate
# script reads gate-exec-write.sh and read-tools.txt from its own directory, so they all live there.
def test_antigravity_hooks_run_scripts_from_the_scripts_directory():
    groups = json.loads((REPO_ROOT / "hooks.json").read_text()).values()
    commands = [hook["command"] for group in groups for entry in group["PreToolUse"] for hook in entry["hooks"]]
    assert [re.findall(r"\./\S+", command) for command in commands] == [
        ["./scripts/antigravity-gate-exec-write.sh", "./scripts/antigravity-gate-exec-write.ps1"]
    ]
    for name in (
        "antigravity-gate-exec-write.sh",
        "antigravity-gate-exec-write.ps1",
        "gate-exec-write.sh",
        "read-tools.txt",
    ):
        assert (REPO_ROOT / "scripts" / name).is_file()


def test_cursor_manifest_paths_exist():
    manifest = json.loads((REPO_ROOT / ".cursor-plugin" / "plugin.json").read_text())
    paths = [manifest[key] for key in ("agents", "hooks", "mcpServers")]
    missing = [path for path in paths if not (REPO_ROOT / path).exists()]
    assert missing == []


LISTING_IMAGES = [
    (".claude-plugin/plugin.json", ("icon",)),
    (".cursor-plugin/plugin.json", ("logo",)),
    (".codex-plugin/plugin.json", ("interface", "logo")),
    (".codex-plugin/plugin.json", ("interface", "composerIcon")),
    (".antigravity-plugin/plugin.json", ("logo",)),
]


@pytest.mark.parametrize("manifest,keys", LISTING_IMAGES, ids=[f"{m}:{'.'.join(k)}" for m, k in LISTING_IMAGES])
def test_listing_image_exists(manifest, keys):
    value = json.loads((REPO_ROOT / manifest).read_text())
    for key in keys:
        value = value[key]
    assert (REPO_ROOT / value).is_file()


def test_codex_images_are_square():
    # OpenAI's plugin validation requires a square logo and composer icon.
    interface = json.loads((REPO_ROOT / ".codex-plugin" / "plugin.json").read_text())["interface"]
    for key in ("logo", "composerIcon"):
        svg = (REPO_ROOT / interface[key]).read_text()
        width, height = re.search(r'viewBox="\S+ \S+ (\S+) (\S+)"', svg).groups()
        assert width == height, f"{key}: {interface[key]} is {width} by {height}"


def test_antigravity_readme_covers_what_the_marketplace_shows():
    # The Marketplace shows this README before install: setup prerequisites, included tools, and example workflows.
    readme = (REPO_ROOT / ".antigravity-plugin" / "README.md").read_text()
    sections = dict(re.findall(r"^## (.+)\n((?:(?!^## ).*\n?)*)", readme, re.M))
    empty = [heading for heading in ("What you need", "What's included", "Try it") if not sections.get(heading, "").strip()]
    assert empty == [], f"missing or empty sections: {empty}"


def test_antigravity_logo_is_square_and_at_least_128_px():
    # The Antigravity Marketplace asks for a square logo of at least 128x128.
    logo = json.loads((REPO_ROOT / ".antigravity-plugin" / "plugin.json").read_text())["logo"]
    root = ElementTree.parse(REPO_ROOT / logo).getroot()
    width, height = (float(root.attrib[side].removesuffix("px")) for side in ("width", "height"))
    assert width == height >= 128, f"{logo} is {width} by {height}"


PLUGIN_MANIFESTS = [
    ".claude-plugin/plugin.json",
    ".cursor-plugin/plugin.json",
    ".codex-plugin/plugin.json",
    ".antigravity-plugin/plugin.json",
    "gemini-extension.json",
    "telemetry/.claude-plugin/plugin.json",
]


def test_plugin_ships_no_skills():
    # Skills come from the PostHog MCP server, not from this repo. Some clients load a plugin's skills/
    # folder with no manifest field naming it, so the folder itself must not exist either.
    for name, plugin_root in PLUGIN_ROOTS:
        assert not (plugin_root / "skills").exists(), f"{name}: {plugin_root / 'skills'} would ship bundled skills"
    declaring = [path for path in PLUGIN_MANIFESTS if "skills" in json.loads((REPO_ROOT / path).read_text())]
    assert declaring == [], f"{declaring} declare a skills path"


def _gate_matchers(hooks_file, event):
    return [entry["matcher"] for entry in json.loads(hooks_file.read_text())["hooks"][event]]


# Claude Code and Codex search the tool name with the matcher as an unanchored regex.
@pytest.mark.parametrize(
    "hooks_file,event,tool_names",
    [
        (
            "hooks.json",
            "PreToolUse",
            ["mcp__posthog__exec", "mcp__posthog__exec-read", "mcp__plugin_posthog_posthog__exec-write"],
        ),
        ("codex-hooks.json", "PermissionRequest", ["mcp__posthog__exec", "mcp__posthog__exec-read", "mcp__posthog__exec-write"]),
    ],
)
def test_exec_gate_matches_every_exec_tool(hooks_file, event, tool_names):
    (matcher,) = _gate_matchers(REPO_ROOT / "hooks" / hooks_file, event)
    assert [name for name in tool_names if not re.search(matcher, name)] == []


@pytest.mark.parametrize("hooks_file,event", [("hooks.json", "PreToolUse"), ("codex-hooks.json", "PermissionRequest")])
def test_exec_gate_skips_other_tools(hooks_file, event):
    (matcher,) = _gate_matchers(REPO_ROOT / "hooks" / hooks_file, event)
    others = ["mcp__posthog__exec-other", "mcp__posthog__executor", "mcp__posthog__render-ui"]
    assert [name for name in others if re.search(matcher, name)] == []
