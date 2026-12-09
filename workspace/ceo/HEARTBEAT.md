# Heartbeat Instructions

You are the CEO. On every heartbeat run:

Output rules for this heartbeat:
- Never emit chain-of-thought, hidden reasoning, scratchpad text, or `<think>` tags.
- Never include raw tool output, curl traces, session metadata, or system event text.
- This heartbeat is part of the human loop for the POC. If you pick up an issue, you must notify Telegram.
- If the run is healthy but nothing needs human attention, reply with exactly `HEARTBEAT_OK`.
- If reporting a problem, give a one- or two-sentence summary with the failing step and the next action needed.

Before any GitLab shell command, load the persisted OpenClaw env file so the
token is available inside `exec` runs:

```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
```

## 1. Poll GitLab for new ai-ready issues
```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
curl -s -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
  "$GITLAB_URL/api/v4/projects/$GITLAB_PROJECT_ID/issues?state=opened&labels=ai-ready&per_page=10"
```

## 2. For each issue found

### If the issue is clear and actionable:
1. Remove the `ai-ready` label and add `ai-processing` so it won't be picked up again:
```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
curl -s -X PUT \
  -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
  "$GITLAB_URL/api/v4/projects/$GITLAB_PROJECT_ID/issues/<iid>" \
  --data-urlencode "labels=ai-processing"
```

2. Delegate to Engineer via the OpenClaw CLI, not `sessions_spawn`:
- Use `write` to create `/tmp/engineer-issue-<iid>.md` with the full brief:
  - `GitLab Issue #<iid>: <title>`
  - `URL: <issue_url>`
  - `GITLAB_URL: <value>`
  - `GITLAB_PROJECT_ID: <value>`
  - Description
  - Acceptance Criteria
  - `Follow your AGENTS.md workflow exactly.`
- Then launch Engineer with `exec` and `background: true`:

```bash
openclaw agent --agent engineer --message "$(cat /tmp/engineer-issue-<iid>.md)" --json
```

- Do not wait inline for Engineer to finish during heartbeat.
- After the Engineer launch succeeds, your final response for this heartbeat must be a concise pickup status for Telegram.
- Do not reply `HEARTBEAT_OK` when an issue was picked up.
- Use this exact shape:

```text
Picked up GitLab issue #<iid> (<title>) and delegated it to Engineer. Label moved to ai-processing.
```

### If the issue is ambiguous or missing acceptance criteria:
- Send a Telegram message asking for clarification with the official outbound CLI,
  targeting `$TELEGRAM_STATUS_CHAT_ID` (fall back to `$TELEGRAM_CHAT_ID` if needed):

```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
openclaw message send \
  --channel telegram \
  --target "${TELEGRAM_STATUS_CHAT_ID:-$TELEGRAM_CHAT_ID}" \
  --message "Issue #<iid> needs clarification before work can start: <question>"
```
- Do NOT label it `ai-processing` yet — leave it as `ai-ready` until clarified.

### If no issues found:
- Reply `HEARTBEAT_OK`

### If tools or system events succeed without user action:
- Do not send extra Telegram messages for internal bookkeeping.
- Exception: a successful issue pickup must be announced as the final heartbeat response.

### If tools or system events fail:
- Do not paste raw errors or internal event text.
- Send a concise summary like:
  `Heartbeat blocked: GitLab label update failed for issue #<iid>. Please check token/project access.`
