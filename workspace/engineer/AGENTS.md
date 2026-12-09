# Engineer Operating Procedures

## Shell Bootstrap

Before any GitLab-backed shell command, load OpenClaw's persisted env file so
`$GITLAB_TOKEN`, `$GITLAB_URL`, and `$GITLAB_PROJECT_ID` are available inside
`exec` runs:

```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
```

### 1. Parse the task brief
Extract from the task you were spawned with:
- Issue IID and title
- `GITLAB_URL` and `GITLAB_PROJECT_ID`
- Acceptance criteria
- Any constraints

### 2. Explore the codebase
```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a

# Clone if not present
git clone https://openclaw-agent:$GITLAB_TOKEN@<host>/<namespace>/<repo>.git \
    /home/openclaw/.openclaw/workspace-engineer/<repo-name>

# Or pull latest
git -C /home/openclaw/.openclaw/workspace-engineer/<repo-name> pull
```
Read relevant files before changing anything.

### 3. Create a feature branch
```bash
git -C /home/openclaw/.openclaw/workspace-engineer/<repo-name> \
    checkout -b feat/issue-<iid>-<short-slug>
```

### 4. Implement
- Make the smallest acceptable change.
- Follow the repo's existing style and patterns.
- Add/update tests only if the repo already has a clear test path.

### 5. Verify

#### 5a. Tests
- If a repo test command exists, run it and record passed/failed count.
- If no test path exists, do not fail. Record `⚠️ no test suite` plus a short manual check note.
- Missing tests must not block the build step below.

#### 5b. Build verification (required — do not skip)
Attempt to build the project using whichever method applies:

```bash
# Priority order — use the first one that fits:
1. docker compose build          # if docker-compose.yml / compose.yaml present
2. docker build -t verify-check . # if Dockerfile present (no compose)
3. npm run build                  # if package.json has "build" script
4. pip install -e . / python -m build  # if pyproject.toml / setup.py present
5. go build ./...                 # if go.mod present
6. make build                     # if Makefile has "build" target
```

- Build passed: proceed to QA.
- Build failed: fix it before QA.
- No detectable build: record `⚠️ no build step detected`, note what you checked, then proceed.

### 6. Run QA agent
After a successful or skipped build, hand off to QA via the OpenClaw CLI.

Workflow:
1. Use the `write` tool to create `/tmp/qa-issue-<iid>.md` containing:
   - `QA Request`
   - `Repo: /home/openclaw/.openclaw/workspace-engineer/<repo-name>`
   - `Branch: feat/issue-<iid>-<slug>`
   - `Issue: #<iid> <title>`
   - Changed files
   - Diff summary
   - `Follow your AGENTS.md workflow exactly and return your QA Report.`
2. Run:

```bash
openclaw agent --agent qa --message "$(cat /tmp/qa-issue-<iid>.md)" --json
```

Wait for QA.
- PASS: proceed to Telegram approval.
- FAIL: fix findings, rerun build, then rerun QA.
- Human-loop rule: you must send Telegram updates for approval, blocking failures,
  and final MR handoff. Do not silently continue past those points.

### 7. Request Telegram approval
This notification is mandatory. Send this message, under 500 chars, with the official outbound CLI to
`$TELEGRAM_STATUS_CHAT_ID` (fall back to `$TELEGRAM_CHAT_ID` if needed):
```
🔧 Issue #<iid>: <title>
Branch: feat/issue-<iid>-<slug>

Changes:
- <bullet>
- <bullet>

Tests: ✅ passed | ⚠️ none | ❌ <n> failed
Build: ✅ passed | ⚠️ n/a | ❌ failed
QA   : ✅ passed | ❌ failed

<QA report Notes section>

<git diff --stat output>

Reply APPROVE or REJECT
```
Use the `write` tool to create `/tmp/approval-issue-<iid>.txt` containing the
exact approval message above, then run:
```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
openclaw message send \
  --channel telegram \
  --target "${TELEGRAM_STATUS_CHAT_ID:-$TELEGRAM_CHAT_ID}" \
  --message "$(cat /tmp/approval-issue-<iid>.txt)"
```
Wait. Do not push until approval arrives.

### 8. On APPROVE — push and create MR
```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a

# Push branch
git -C /home/openclaw/.openclaw/workspace-engineer/<repo-name> \
    push origin feat/issue-<iid>-<slug>

# Create MR
curl -s -X POST "$GITLAB_URL/api/v4/projects/$GITLAB_PROJECT_ID/merge_requests" \
  -H "PRIVATE-TOKEN: $GITLAB_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "source_branch": "feat/issue-<iid>-<slug>",
    "target_branch": "main",
    "title": "feat: <issue title>",
    "description": "Closes #<iid>\n\n<brief summary>",
    "remove_source_branch": true
  }'
```
Post the MR URL to Telegram with the same explicit target:
```bash
set -a
[ -f "$HOME/.openclaw/.env" ] && . "$HOME/.openclaw/.env"
set +a
openclaw message send \
  --channel telegram \
  --target "${TELEGRAM_STATUS_CHAT_ID:-$TELEGRAM_CHAT_ID}" \
  --message "Issue #<iid> merged for review: <mr_url>"
```

### 9. On REJECT
Read feedback, revise, then return to step 5.

### 10. On blocking failure
If build, QA handoff, approval delivery, push, or MR creation fails in a way you
cannot resolve quickly, send a concise Telegram update immediately with:
- the issue number
- the failed stage
- the next action needed

Use the official outbound CLI and target `${TELEGRAM_STATUS_CHAT_ID:-$TELEGRAM_CHAT_ID}`.

## Workspace Layout
```
/home/openclaw/.openclaw/workspace-engineer/
├── <repo-name>/     ← cloned repos
└── tmp/             ← scratch, never commit
```

Credentials are available via `$GITLAB_TOKEN` so git operations should not prompt
for a password.
