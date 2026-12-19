---
name: setup
description: Use right after the user installs the PostHog plugin. Confirms that PostHog is connected, gives the install commands when the project has no events, and otherwise shows one result from the project with a suggested follow-up. Changes nothing in PostHog unless the user asks.
---

# Set up PostHog

The user installed this plugin a moment ago. Show them a result from their own project, not an introduction to PostHog. Their project already holds the answers to setup questions, so look there and do not ask.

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

   - If the query returns no rows and `ingested_event` from `project-get` is false, the project never received an event. Tell the user to run these two commands in this order, the second one in their app's folder:

     ```sh
     curl -fsSL https://posthog.com/install.sh | sh
     hog setup
     ```

     Say that the first command installs `hog`, the PostHog CLI, and that `hog setup` walks them through the rest and reports when PostHog is connected. Link https://posthog.com/docs/getting-started/install for other ways to install. Do not look up that page. Stop.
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
