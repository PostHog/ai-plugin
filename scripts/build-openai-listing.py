#!/usr/bin/env python3
import argparse
import json
import re
import sys
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
LISTING_NAME = "posthog"
CATEGORIES = {
    "Business & Operations",
    "Communication",
    "Creativity",
    "Data & Analytics",
    "Developer Tools",
    "Education & Research",
    "Entertainment",
    "Finance",
    "Healthcare",
    "Other",
    "Productivity",
    "Scientific Research",
    "Security",
    "Travel",
}
TEXT_LIMITS = {"displayName": 30, "shortDescription": 30, "developerName": 80, "longDescription": 4000}
URL_FIELDS = ["websiteURL", "supportURL", "privacyPolicyURL", "termsOfServiceURL"]
BRAND_COLOR_BACKGROUNDS = {"brandColor": "#FFFFFF", "brandColorDark": "#212121"}


def luminance(hex_color):
    channels = [int(hex_color[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    r, g, b = (c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in channels)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    high, low = sorted((luminance(a), luminance(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def file_inside(root, relative):
    if not isinstance(relative, str) or not relative:
        return False
    path = (root / relative).resolve()
    return path.is_relative_to(root.resolve()) and path.is_file()


def front_matter(skill_md):
    match = re.match(r"^---\n(.*?)\n---\n", skill_md.read_text(), re.S)
    if not match:
        return {}
    fields = dict(line.split(":", 1) for line in match.group(1).splitlines() if ":" in line)
    return {key.strip(): value.strip().strip("\"'") for key, value in fields.items()}


def interface_problems(root, interface):
    problems = []
    for field, limit in TEXT_LIMITS.items():
        value = interface.get(field)
        if not isinstance(value, str) or not value.strip():
            problems.append(f"interface.{field} is missing")
        elif len(value) > limit:
            problems.append(f"interface.{field} is {len(value)} characters; the limit is {limit}")
    if interface.get("category") not in CATEGORIES:
        problems.append(f"interface.category {interface.get('category')!r} is not one of OpenAI's categories")
    prompts = interface.get("defaultPrompt", [])
    if len(prompts) > 3:
        problems.append(f"interface.defaultPrompt has {len(prompts)} prompts; the limit is 3")
    for prompt in prompts:
        if len(prompt) > 128 or "\n" in prompt or "@" in prompt:
            problems.append(f"interface.defaultPrompt {prompt!r} must be one line of at most 128 characters with no @mention")
    for field in URL_FIELDS:
        if not str(interface.get(field, "")).startswith("https://"):
            problems.append(f"interface.{field} must be an https URL")
    for field, background in BRAND_COLOR_BACKGROUNDS.items():
        color = interface.get(field)
        if color is None:
            continue
        if not re.fullmatch(r"#[0-9A-Fa-f]{6}", color):
            problems.append(f"interface.{field} must be a six-digit hex color")
        elif contrast(color, background) < 2:
            problems.append(f"interface.{field} needs 2:1 contrast against {background}")
    for field in ("logo", "composerIcon", "logoDark", "composerIconDark"):
        if field in interface and not file_inside(root, interface[field]):
            problems.append(f"interface.{field} {interface[field]!r} is not a file in the listing")
    return problems


def skill_problems(root):
    skills_dir = root / "skills"
    if not skills_dir.is_dir():
        return ["plugin_skills_directory_missing: the manifest declares skills/ but the folder does not exist"], set()
    problems, included = [], set()
    for entry in sorted(path for path in skills_dir.iterdir() if path.is_dir()):
        if entry.name.startswith("."):
            problems.append(f"skill_directory_hidden: skills/{entry.name}")
            continue
        skill_md = entry / "SKILL.md"
        if not skill_md.is_file():
            problems.append(f"skill_manifest_missing: skills/{entry.name} has no SKILL.md")
            continue
        fields = front_matter(skill_md)
        if not fields.get("name") or not fields.get("description"):
            problems.append(f"skills/{entry.name}/SKILL.md needs name and description in its front matter")
            continue
        if len(fields["description"]) > 1024:
            problems.append(f"skill_description_too_long: skills/{entry.name} description is {len(fields['description'])} characters")
        agent = entry / "agents" / "openai.yaml"
        if agent.is_file():
            for key in ("display_name", "short_description"):
                if not re.search(rf"^interface:\s*\n(?:\s+.*\n)*?\s+{key}:\s*\S", agent.read_text(), re.M):
                    problems.append(f"skill_agent_{key}_missing: skills/{entry.name}/agents/openai.yaml")
        included.add(f"skills/{entry.name}/SKILL.md")
    return problems, included


def listing_problems(root):
    manifest = json.loads((root / ".codex-plugin" / "plugin.json").read_text())
    openai_extension = manifest.get("extensions", {}).get("com.openai", {})
    problems = []
    if (root / ".app.json").exists() or manifest.get("apps") is not None or openai_extension.get("apps") is not None:
        problems.append("app_configuration_excluded: remove .app.json and every apps entry; the portal adds the app link")
    if manifest.get("name") != LISTING_NAME:
        problems.append(f"plugin_name_mismatch: name must stay {LISTING_NAME!r}")
    problems += interface_problems(root, manifest.get("interface", {}))
    if not file_inside(root, manifest.get("mcpServers")):
        problems.append(f"mcpServers {manifest.get('mcpServers')!r} is not a file in the listing")
    included_skills = set()
    if "skills" in manifest:
        found, included_skills = skill_problems(root)
        problems += found
    onboarding = openai_extension.get("onboardingSkill")
    if onboarding is not None and onboarding.removeprefix("./") not in included_skills:
        problems.append(f"extensions.com.openai.onboardingSkill {onboarding!r} is not an included skill's SKILL.md")
    return problems


def build_zip(root, out_dir):
    version = json.loads((root / ".codex-plugin" / "plugin.json").read_text())["version"]
    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / f"{LISTING_NAME}-{version}.zip"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(root.rglob("*")):
            if path.name != ".DS_Store":
                archive.write(path, path.relative_to(root).as_posix())
    return target


def main():
    parser = argparse.ArgumentParser(
        description="Check PostHog's listing in OpenAI's plugin directory against OpenAI's upload rules, then zip it for upload."
    )
    parser.add_argument("--source", type=Path, default=REPO_ROOT / "openai-listing")
    parser.add_argument("--out", type=Path, default=Path.cwd())
    args = parser.parse_args()
    problems = listing_problems(args.source)
    if problems:
        print("\n".join(problems), file=sys.stderr)
        return 1
    print(build_zip(args.source, args.out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
