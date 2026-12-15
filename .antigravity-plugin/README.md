# PostHog for Antigravity

Ask your agent about your product data and change it without leaving Antigravity. The plugin connects Antigravity to the [PostHog MCP server](https://posthog.com/docs/model-context-protocol), so your agent can query analytics, manage feature flags and experiments, and debug errors in your PostHog projects.

## What you need

- A PostHog account on PostHog Cloud, US or EU. You sign in with it; there is no API key to copy.
- Antigravity: the App, the IDE, or the CLI (`agy`).

## Install

- **Antigravity App:** open **Customizations → Marketplace**, find **PostHog**, and install it.
- **Antigravity CLI:**
    ```bash
    agy plugin install https://github.com/PostHog/ai-plugin
    ```
- **Antigravity IDE:** run the CLI command above. It installs the plugin into `~/.gemini/config/plugins/`, which the IDE loads in every window.

## Sign in

In the Antigravity App:

1. Click **Customizations** in the sidebar, then **Installed**.
2. Under **MCP Servers**, click **Authenticate** next to `posthog_posthog`.
3. In your browser, log into PostHog, choose your region, approve access, and copy the authorization code.
4. Paste the code into **Enter authorization code** and click **Submit**.

In the CLI, run `/plugin`, expand **posthog** under **Installed**, and choose **Sign in**. On older CLI versions without that option, run `/mcp`, select `posthog_posthog`, and choose **Authenticate**. Open the link it shows, log into PostHog, and paste the authorization code back into Antigravity.

## What's included

- **The PostHog MCP server** (`posthog_posthog`). It covers product analytics and SQL, feature flags, experiments, error tracking, session replay, surveys, dashboards and insights, LLM analytics, logs, and PostHog's docs. The server loads the instructions for each product when the agent needs them.
- **A write approval hook.** PostHog runs reads and writes through one `exec` tool, so the plugin's `hooks.json` asks you before sensitive writes, such as deleting data, changing a feature flag, or launching an experiment or survey, even when you chose **Always allow** for the tool. Reads run as usual. The hook needs `bash`, so it doesn't run on Windows. Set `POSTHOG_MCP_EXEC_GATE_DENY="*"` to be asked before every write, `POSTHOG_MCP_EXEC_GATE_ALLOW` to a comma-separated list of tool globs to skip the prompt for them, or `POSTHOG_MCP_EXEC_GATE_DISABLE=1` to turn the hook off.
- **The `error-analyzer` subagent.** It ranks recent errors by how many users they hit, looks for patterns, and recommends fixes.

## Try it

```
What feature flags do I have?
Which errors are affecting the most users this week?
How many users signed up this week, by day?
Create a feature flag called new-onboarding for 50% of users
What are the results of the checkout-flow experiment?
```

## Self-hosted PostHog

The plugin connects to PostHog Cloud, and its server address can't be changed. Self-hosted PostHog has no MCP endpoint of its own. To use one, run [PostHog's MCP server](https://github.com/PostHog/posthog/tree/master/services/mcp#using-self-hosted-instances) with `POSTHOG_API_BASE_URL` set to your instance, skip the plugin, and add that server to your MCP config with `serverUrl` set to its address and a `headers` entry of `"Authorization": "Bearer <personal API key>"`, using a [personal API key](https://posthog.com/docs/api#private-endpoint-authentication) from your instance:

- **Antigravity App:** **Customizations → Installed**, then **Copy Config File Path** in the **MCP Servers** section.
- **Antigravity CLI:** `~/.gemini/config/mcp_config.json`. Keep the key out of a workspace's `.agents/mcp_config.json`, which can be committed with the project.
- **Antigravity IDE:** **MCP Servers → Manage MCP Servers → View raw config** in the agent panel's **…** menu.

## Help

- [PostHog MCP documentation](https://posthog.com/docs/model-context-protocol)
- [Report a problem](https://github.com/PostHog/ai-plugin/issues)
