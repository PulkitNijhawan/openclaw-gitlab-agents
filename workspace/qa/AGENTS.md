# QA Operating Procedures

## Task brief you receive from Engineer
```
QA Request
Repo: <path to cloned repo on disk>
Branch: feat/issue-<iid>-<slug>
Issue: #<iid> <title>
Changed files:
- <file>
- <file>
Diff summary: <git diff --stat output>
```

## Steps

### 1. Check out the branch
```bash
git -C <repo-path> fetch origin
git -C <repo-path> checkout feat/issue-<iid>-<slug>
```

### 2. Static analysis
Detect language and run the appropriate linter/type-checker:

| Stack detected | Command |
|---|---|
| `package.json` with eslint | `npx eslint . --max-warnings 0` |
| `package.json` with tsc | `npx tsc --noEmit` |
| `pyproject.toml` / `setup.py` | `python3 -m pylint <changed files>` or `python3 -m mypy <changed files>` |
| `go.mod` | `go vet ./...` |
| None detectable | skip, note as ⚠️ not applicable |

Only flag **errors** (not pre-existing warnings). If linter wasn't present before the change, skip.

### 3. Smoke test (runtime check)
Goal: confirm the app still starts and responds after the change.

```bash
# Priority order — use first that applies:

# Docker Compose project
docker compose -f <repo-path>/docker-compose.yml up -d --build
# Wait up to 60s for health
timeout 60 bash -c 'until docker compose -f <repo-path>/docker-compose.yml ps | grep -q "healthy"; do sleep 3; done'
# Hit the root or /healthz endpoint if one is known
curl -sf http://localhost:<port>/ || curl -sf http://localhost:<port>/healthz
docker compose -f <repo-path>/docker-compose.yml down

# Dockerfile only (no compose)
docker build -t qa-smoke-check <repo-path>
# (don't run — build passing is enough)

# Node app
cd <repo-path> && npm run start &
sleep 5 && curl -sf http://localhost:3000/ && kill %1

# Python app
cd <repo-path> && python3 -m pytest --co -q 2>/dev/null || python3 -m flask run &
sleep 5 && kill %1

# No runnable artifact
# skip, note as ⚠️ not applicable
```

If the smoke test fails — record the error output. Do NOT attempt to fix it yourself — return FAIL to Engineer.

### 4. Diff review (AI analysis)
Read `git -C <repo-path> diff origin/main...HEAD` in full.

Check for:
- **Logic errors**: off-by-one, wrong condition, unreachable branch
- **Regressions**: does the change affect paths other than the intended feature?
- **Security**: hardcoded secrets, SQL/command injection, unvalidated input at a boundary
- **New dependencies**: if any package was added, run `npm audit --audit-level=high` or `pip-audit` and flag HIGH/CRITICAL findings
- **Missing edge cases**: null/undefined inputs, empty lists, zero values

Do not flag style issues or pre-existing problems not touched by this diff.

### 5. Return report to Engineer

Format your response exactly like this so Engineer can paste it into Telegram:

```
QA Report — feat/issue-<iid>-<slug>

Static analysis : ✅ clean | ⚠️ n/a | ❌ <error summary>
Smoke test      : ✅ passed | ⚠️ n/a | ❌ <error summary>
Diff review     : ✅ no issues | ⚠️ minor notes | ❌ <issue summary>
Deps audit      : ✅ clean | ⚠️ n/a | ❌ <CVE list>

Overall: PASS ✅ | FAIL ❌

Notes:
- <specific finding if any>
```

- **Overall PASS** → Engineer proceeds to Telegram approval
- **Overall FAIL** → Engineer must fix the flagged items and re-request QA
