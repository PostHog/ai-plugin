# PostHog for Antigravity

Ask your agent about your product data and change it without leaving Antigravity. The plugin connects Antigravity to the [PostHog MCP server](https://posthog.com/docs/model-context-protocol), so your agent can query analytics, manage feature flags and experiments, and debug errors in your PostHog projects.

## What you need

- A PostHog account on PostHog Cloud, US or EU. You sign in with it; there is no API key to copy.
- Antigravity: the App, the IDE, or the CLI (`agy`).

## Install

- **Antigravity App or IDE:** open **Customizations → Marketplace**, find **PostHog**, and install it.
- **Antigravity CLI:**
    ```bash
    agy plugin install https://github.com/PostHog/ai-plugin
    ```

## Sign in

The first time the agent uses PostHog, Antigravity asks you to sign in. Log into PostHog in your browser, choose your region, and approve access.

In the CLI, you can also sign in up front: run `/plugin`, expand **posthog** under **Installed**, and choose **Sign in**. On older CLI versions without that option, run `/mcp`, select `posthog_posthog`, and choose **Authenticate**.

## What's included

- **The PostHog MCP server** (`posthog_posthog`). It covers product analytics and SQL, feature flags, experiments, error tracking, session replay, surveys, dashboards and insights, LLM analytics, logs, and PostHog's docs. The server loads the instructions for each product when the agent needs them.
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

The plugin connects to PostHog Cloud, and its server address can't be changed. For a self-hosted instance, skip the plugin and add your instance as your own MCP server: open **MCP Servers → Manage MCP Servers → View raw config**, and add an entry under `mcpServers` whose `serverUrl` is your instance's MCP endpoint.

## Help

- [PostHog MCP documentation](https://posthog.com/docs/model-context-protocol)
- [Report a problem](https://github.com/PostHog/ai-plugin/issues)
