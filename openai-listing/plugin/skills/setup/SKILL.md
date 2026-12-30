---
name: setup
description: Use right after the user installs the PostHog plugin. Confirms that PostHog is connected, adds PostHog to the user's app when the project has no events, and otherwise shows one result from the project with a suggested follow-up. Changes nothing in PostHog unless the user asks.
---

# Set up PostHog

The user installed this plugin a moment ago. Show them a result from their own project, not an introduction to PostHog. Their project already holds the answers to setup questions, so look there and do not ask, unless a step below tells you to.

The user can also open with a request of their own. In that case, confirm the connection with step 1, then handle the request and ignore steps 2 to 7.

Get all data through the PostHog tools, never through a browser. Create or change something in PostHog only when the user asks for it.

PostHog can give you one `exec` tool in place of separate tools. In that case, call each tool below through `exec` with `call <tool> <json_input>`, except `get-started`. Run `info <tool>` first when you do not know a tool's inputs.

1. Call `user-get` with `@me` and `project-get` with no ID, in parallel.
   - If the PostHog tools are missing, or PostHog reports that the user is signed out, explain that PostHog connects from this app's plugin settings and that the user can send their message again after that. Keep keys, passwords, and other credentials out of the chat: do not request them. Stop.
   - When PostHog is connected, name the project and organization in one short line and go straight to step 2.
   - Take the project name from `project-get`. `project-get` gives the organization as an ID. Take the organization name from the entry in the `user-get` `organizations` list that has that ID. Do not use the `organization` field of `user-get`: it can name a different organization.
2. If the `get-started` tool is listed, call it. Help the user follow the steps that it returns, then stop. If the call fails because the tool is not available, go to step 3.
3. Call `execute-sql` with this query:

   ```sql
   SELECT event, count() AS total FROM events WHERE timestamp > now() - INTERVAL 7 DAY GROUP BY event ORDER BY total DESC LIMIT 10
   ```

   - If the query returns no rows and `ingested_event` from `project-get` is false, the project never received an event. Say so in one line, then add PostHog to the user's app with these steps:
     1. Find the app. If this folder has no app in it, ask one question: which site or app should get PostHog, and is its code in a folder on this computer, in a GitHub repository, or in a website builder such as Webflow or Shopify? End your turn with that question, and go on when the user answers.
     2. Add PostHog. Do the work yourself whenever you can edit the code. Do not give the user commands to run in that case.
        - **You can edit the code**, in this folder or in the one that the user named: look for a PostHog project token in the app first. If it has one that is not the `api_token` from `project-get`, do not change it. Tell the user that the app already sends to a different PostHog project, ask which project it should use, and end your turn. Otherwise, run `learn posthog:installing-posthog-in-a-codebase` and follow it, except for its last checks. Step 3 below replaces them. If a docs page says to install with `hog`, use the steps on that page for adding the SDK by hand. On a plain HTML site, put the web snippet with the project's key straight into the pages. The key is public, so do not add a build step to hide it.
        - **The code is on GitHub and you cannot edit it here**: run `learn posthog:installing-posthog-from-chat` and follow it. PostHog's setup agent opens a pull request.
        - **The code is only on the user's computer and you cannot edit it here**, as in a normal ChatGPT conversation: tell the user to open the app's folder in Codex and ask there to set up PostHog. If they prefer their own terminal, give them `curl -fsSL https://posthog.com/install.sh | sh` and then `hog setup`, to run in that folder.
        - **The site is in a website builder**: run `learn posthog:instrument-integration references/js.md`, give the user the web snippet with their `api_token` and `api_host` in it, and say where to paste it. Then do step 3 with the live site.
     3. Get the first event now, before any deploy. Start the app yourself and leave it running. Send the user its address and ask them to open it once in their own browser. Do not open it with a browser of your own and do not send a test event, because PostHog ignores automated browsers.
     4. Call `project-get` every 5 seconds, for up to 2 minutes, until `ingested_event` is true. It turns true seconds after the first event. Do not use `execute-sql` for this check: a new event can take several minutes to show in a query. If it stays false, ask the user to check that the page opened, turn off any ad blocker, accept any cookie banner, and reload the page. Then check again. If it is still false, find the cause and fix it.
     5. Tell the user that PostHog received the first event from their app, and that it shows in **Activity** in PostHog within a few minutes. Then say what is left before it counts real visitors, such as deploying the change, and offer to help with that. Stop.
   - If the query returns no rows and `ingested_event` is true, tell the user that the project received no events in the last 7 days. Offer to help find the cause. Stop.
4. Call `insights-trending-retrieve`. If `$pageview` is in the step 3 results, also call `web-analytics-weekly-digest`. Make the two calls in parallel.
5. Show one result. Use the first option that applies:
   - The team's most-viewed insight from step 4. Call `insight-query` to get its results.
   - The weekly web digest from step 4.
   - A trend of the top event from step 3 over the last 14 days. Call `query-trends` to get it.
6. Choose one next step to offer. Use the first option that applies:
   - The step 3 results include `$exception`: offer to show the errors that affect the most users.
   - The step 3 results include a signup event and a later event, such as a purchase: offer a funnel from the first event to the second event.
   - Otherwise, offer to break down the step 5 result by one property.
7. Fill in this template and send only the result:

```
**PostHog is ready, [first name].** This is from [project] in [organization].

[the step 5 result]
[one sentence about the biggest change in it]

[the step 6 offer, as one question]
```
