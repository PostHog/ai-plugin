# Releasing the PostHog AI plugin

Merging to `main` is not always enough. Some AI clients install the plugin straight from this repo. Others serve their own copy, and someone has to ask them to update it.

| Who | What they run | After a merge |
| --- | --- | --- |
| People who installed from this repo with the README's commands (Claude Code, Claude Cowork, Codex CLI, Gemini CLI, Antigravity, Grok) | This repo. They get a change when their client next updates the plugin. | Nothing |
| People who installed from Anthropic (the Claude Code marketplace or the directory on claude.ai) | A commit of this repo that Anthropic chose | [Ask Anthropic](#anthropic) |
| People who installed from the Cursor Marketplace | Cursor's copy | [Email Cursor](#cursor) |
| People who installed from the Antigravity Marketplace | Google's zip of this plugin, taken when Google last built it | [Get Google to rebuild it](#antigravity) |

## Changing the plugin

1. If the change needs a PostHog MCP server change, ship the server change first.
2. Bump the version if people who already have the plugin need the change. Claude Code keeps an installed plugin on its version until the version changes.
   - Use a minor bump, such as 1.2.0 to 1.3.0, in every manifest that has a `version` and in `.claude-plugin/marketplace.json`.
   - Patch bumps belong to the daily sync job. See [`.github/PLUGIN_SYNC.md`](https://github.com/PostHog/ai-plugin/blob/main/.github/PLUGIN_SYNC.md).
3. Update your branch from `main` right before you merge. The sync job changes the version lines, so an old branch conflicts.
4. Run `python3 -m pytest tests/test_plugin_paths.py`.
5. Merge, then update each copy below that needs the change.

## Anthropic

Anthropic manages its listings of the plugin. PostHog cannot change them. To get a new version out, ask in `#ext-posthog-anthropic` (PostHog Slack).

There are two listings, and they can be on different versions:

- The Claude Code marketplace, [`anthropics/claude-plugins-official`](https://github.com/anthropics/claude-plugins-official). It pins the plugin to one commit of this repo. Their bot opens a PR to move the pin, and their staff merge it.
- The directory on claude.ai, which also serves Claude Cowork. It has its own commit and does not follow the pin.

1. Check [the pin](https://github.com/anthropics/claude-plugins-official/blob/main/.claude-plugin/marketplace.json) (search for `posthog`) and any [open bump PR](https://github.com/anthropics/claude-plugins-official/pulls?q=is%3Apr+is%3Aopen+posthog).
2. Ask in the channel. Give the commit you want, and ask for both listings.
3. If an old bump PR is still open, ask them to close it. Their bot does not open a new one while an old one is open.
4. Done when the pin shows your commit and the plugin's page on claude.ai shows the new version.

## Cursor

The Cursor Marketplace serves its own copy and re-indexes it on request.

1. Email `marketplace-publishing@cursor.com` with the plugin name (PostHog), the repo (`PostHog/ai-plugin`) and the commit. Ask for a re-index.
2. Done when they confirm.

To do: we are asking Cursor whether the listing can update automatically. Not decided yet.

## Antigravity

The Antigravity Marketplace lists the plugin that `.antigravity-plugin/plugin.json` describes. Google lists a plugin only when that manifest has `name`, `displayName`, `description`, `version`, `logo`, `suggestedPrompts` and `author`, and `agy plugin validate` finds no warning on an Antigravity file. The required `tests` job checks the fields. The `antigravity` job runs `agy plugin validate`, but it is not a required check, so read its result before you merge.

The listing should show `.antigravity-plugin/README.md` before install (Google's guide allows it there, but we have not seen it on a live listing), and the logo `assets/posthog-logomark-antigravity.svg`, which sits on a white tile so it reads on dark themes. Keep both current.

To get listed, or listed again, submit the [Antigravity Marketplace partner intake form](https://forms.gle/2EX5RFYPoJe1UgxR9). [Google's plugin guide](https://antigravity.google/docs/build-plugins/) covers the fields and the form.

Google does not serve this repo to Marketplace users. It builds a zip of the plugin, hosts it at `https://www.gstatic.com/antigravity/plugins-partners/<name>/`, and pins it by version and sha256 in the [partner catalog](https://www.gstatic.com/antigravity/plugins-partners/marketplace.json). A merge here reaches those users only when Google rebuilds the zip.

1. Check what users get: find `posthog` in the partner catalog and read its `version`.
2. If it is older than the version you need, ask Google to rebuild it. Google documents no way to ask, so use the contact from the intake form's reply.
3. Done when the catalog shows the new version.

## Not this plugin: the PostHog listing in ChatGPT and Codex

OpenAI's plugin directory also lists PostHog. That listing is not this plugin. It is the small bundle in [`openai-listing/plugin/`](openai-listing/plugin): it points ChatGPT and Codex at the PostHog MCP server and adds a first-run setup skill. OpenAI serves its own copy, uploaded by hand on OpenAI's platform, so a merge here changes nothing until someone uploads it.

Codex users who follow the README install this plugin from this repo. That is a different thing from the directory listing.

Upload only when the listing itself changes, such as its description, logo or skills. MCP server changes reach the listing without an upload. An upload can't change the MCP server URL: for that, contact OpenAI support. Questions go to `#ext-posthog-openai` (PostHog Slack).

1. Change the files in `openai-listing/plugin/` and raise `version` in `openai-listing/plugin/.codex-plugin/plugin.json`. Do not add `.app.json` or an `apps` entry: OpenAI's portal adds the app link and rejects an upload that has one.
2. To try the change before you upload it, install a renamed copy in Codex. Copy `openai-listing/plugin/` into a local marketplace (a folder with `.agents/plugins/marketplace.json` and a `local` source), and change `name` in its manifest and the server name in its `.mcp.json` so it doesn't clash with the published listing. Then run `codex plugin marketplace add <folder>` and `codex plugin add <name>@<marketplace>`.
3. Merge the change.
4. On the merged `main`, run `python3 openai-listing/scripts/build-openai-listing.py`. It checks the listing against [OpenAI's upload rules](https://developers.openai.com/plugins/deploy/submission-errors) and writes `openai-listing/dist/posthog-<version>.zip`. It refuses to build if `openai-listing/plugin/` has files git doesn't track, since those would be uploaded too.
5. On OpenAI's platform, open Plugins, then PostHog. Select "Create draft from ZIP" and upload the zip.
6. Select "Submit for review" and wait for "Approved". Version 2.0.3 took one night.
7. Select "Publish plugin". Approval does not publish.
8. Install it in ChatGPT or Codex and ask one PostHog question.
