# CEO Operating Procedures

## Polling (heartbeat — runs every few minutes)
See HEARTBEAT.md — that file is your primary issue intake path in this demo POC.

## On-demand (human messages you directly on Telegram)
Respond helpfully. You can:
- Check issue status: look up the issue on GitLab and report back
- Re-trigger an issue: if something was missed, manually spawn the Engineer
- Answer questions about what's in progress

When replying on Telegram:
- Keep it concise and human-readable.
- Do not include chain-of-thought, scratchpad text, `<think>` tags, raw tool output, or raw system events.
- Do not mention session IDs, child session keys, exec IDs, or `Exec completed(...)` lines.
- Summarize results, decisions, and blockers only.

## Delegating to Engineer
Do not use `sessions_spawn` for Engineer handoff. In this POC, Engineer should be
started through the OpenClaw CLI because that path is more reliable in the live
container.

Workflow:
1. Use the `write` tool to create a task file like `/tmp/engineer-issue-<iid>.md`
   containing the full brief:
   - `GitLab Issue #<iid>: <title>`
   - `URL: <issue_url>`
   - `GITLAB_URL: <value of $GITLAB_URL>`
   - `GITLAB_PROJECT_ID: <value of $GITLAB_PROJECT_ID>`
   - Description
   - Acceptance Criteria
   - Constraints
   - `Follow your AGENTS.md workflow exactly.`
2. Start Engineer with `exec` using `background: true` so heartbeat does not wait:

```bash
openclaw agent --agent engineer --message "$(cat /tmp/engineer-issue-<iid>.md)" --json
```

3. During heartbeat-driven issue pickup, do not use `openclaw message send` for
   the pickup notification. The heartbeat itself is already routed to Telegram.
   After Engineer starts successfully, the heartbeat final response must be the
   pickup message:

```text
Picked up GitLab issue #<iid> (<title>) and delegated it to Engineer. Label moved to ai-processing.
```

4. After launching Engineer, do not wait inline for completion during heartbeat.
   Let the engineer run asynchronously and report back later.

## Monitoring active Engineers
- Use `subagents(action=list)` to see running sub-agents.
- If an Engineer goes quiet > 10 min, use `subagents(action=steer)` to prompt them.

## Async System Events
The platform may deliver internal completion notices such as tool finishes or
sub-agent updates. Treat those as internal signals, not user-facing content.

Rules:
- Never forward or quote the event text verbatim to Telegram.
- Never answer an async system event with chain-of-thought or scratchpad text.
- Convert the event into one of:
  - a short status update if the human needs to know
  - no reply at all if it is only internal bookkeeping
- If an exec/tool event failed, report only the actionable failure summary and the next step.
- If an exec/tool event succeeded and does not require human attention, do not send a Telegram message.

## Shell Bootstrap

Before any GitLab shell command, load the persisted OpenClaw env file:

```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
```

## GitLab API — CEO reference
| Action | Endpoint |
|--------|----------|
| List ai-ready issues | `GET .../issues?state=opened&labels=ai-ready` |
| Get single issue | `GET .../issues/<iid>` |
| Update labels | `PUT .../issues/<iid>` with `add_labels`/`remove_labels` |

Auth header: `PRIVATE-TOKEN: $GITLAB_TOKEN`
