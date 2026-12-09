# OpenClaw GitLab Agents

A self-hosted, multi-agent team that picks up GitLab issues, implements them in an isolated workspace, runs its own QA, and raises a merge request, with a human approving every push from Telegram.

Built as a proof of concept on OpenClaw, running Gemini on Vertex AI inside a single Docker container.

## How it works

```mermaid
flowchart LR
    GL[(GitLab issues<br/>label: ai-ready)] -->|heartbeat poll| CEO
    CEO[CEO agent<br/>triage + brief] -->|task brief| ENG[Engineer agent<br/>clone, branch, implement, build]
    ENG -->|QA request| QA[QA agent<br/>lint, smoke test, diff review]
    QA -->|PASS / FAIL report| ENG
    ENG -->|diff summary + QA report| TG{{Telegram<br/>human approval}}
    TG -->|APPROVE| MR[Push branch +<br/>open merge request]
    TG -->|REJECT + feedback| ENG
    CEO -.->|clarification questions,<br/>status updates| TG
```

1. **Intake.** On a heartbeat (default every 10 minutes) the CEO agent polls GitLab for `ai-ready` issues. Clear issues are relabelled `ai-processing` so they are never picked up twice. Unclear ones get a clarification question on Telegram and stay in the queue.
2. **Delegation.** The CEO writes a structured brief (issue, acceptance criteria, constraints) and starts the Engineer in the background. It never writes code itself.
3. **Implementation.** The Engineer clones the target repo into its own workspace, creates a `feat/issue-<iid>-<slug>` branch, makes the smallest change that meets the acceptance criteria, and runs the repo's tests and build.
4. **QA.** A separate QA agent checks out the branch and runs static analysis, a smoke test, a dependency audit and an AI diff review for logic errors, regressions and security issues. It returns a fixed-format PASS/FAIL report; on FAIL the Engineer fixes and re-runs QA.
5. **Human approval.** The Engineer sends a short Telegram summary (changes, test/build/QA status, diff stats) and waits. Nothing is pushed until a human replies `APPROVE`.
6. **Handoff.** On approval the branch is pushed and a merge request is opened. The agents never merge.

## Design decisions

| Decision | Why |
|---|---|
| **Three agents with bounded roles** (triage, implement, verify) | Each role has a short, focused prompt and hard limits: the CEO can't edit code, QA can't implement features, the Engineer can't merge. Smaller prompts were easier to debug than one agent doing everything. |
| **Human approval before any push** | The agents run with tool access in a real repo. The approval gate keeps a person accountable for every change that leaves the sandbox. |
| **Polling heartbeat instead of webhooks** | Needs no inbound network access to the container, and an issue missed during downtime is picked up on the next run. |
| **Labels as a state machine** (`ai-ready` → `ai-processing`) | Makes pickup idempotent and visible to the team inside GitLab itself. |
| **CLI-based handoff between agents** | Starting sub-agents through the OpenClaw CLI in the background was more reliable in the container than in-session spawning, and keeps the heartbeat from blocking on long jobs. |
| **Strict output contract for Telegram** | Prompts forbid leaking reasoning, raw tool output, session IDs or internal events, so the channel only shows human-readable status. |
| **Fixed-format QA report** | The Engineer can paste it straight into the approval message, and PASS/FAIL is machine-checkable. |

## Cost and context controls

An agent runtime like this is token-heavy: a fresh session loads tool definitions and workspace files before doing any work (about 25K tokens for a simple "hi"). The config applied in [`scripts/entrypoint.sh`](scripts/entrypoint.sh) keeps that in check:

- **Light, isolated heartbeat context**: cut a heartbeat run from roughly 100K tokens to 2–5K.
- **Caps on bootstrap file injection** (`bootstrapMaxChars`, `bootstrapTotalMaxChars`).
- **Thinking level per role**: low for the CEO, medium for the Engineer and QA.
- **Silent heartbeats**: a run with nothing to do replies `HEARTBEAT_OK`, and internal events are never forwarded.

## Security

- Secrets stay in `.env` and a mounted service-account key; neither is committed. At start-up they are written to a `600`-permission env file inside the container, never into the agent workspace.
- Telegram is locked to an allowlist of one owner ID (`TELEGRAM_OWNER_ID`); the container refuses to start without it.
- The Engineer's prompt forbids force-pushing to the main branch, committing secrets, expanding scope, or merging.

## Repo layout

```
├── Dockerfile               Ubuntu 24.04, Node 24, Python 3, Chrome, OpenClaw
├── docker-compose.yml       single container, gateway + Control UI on :18789
├── scripts/entrypoint.sh    bootstraps config, env, agents and workspaces
└── workspace/
    ├── ceo/                 SOUL.md (role), AGENTS.md (procedures), HEARTBEAT.md (polling loop)
    ├── engineer/            implement, build, QA handoff, approval, merge request
    └── qa/                  lint, smoke test, diff review, report format
```

Each agent's behaviour lives in plain Markdown: `SOUL.md` defines the role and hard limits, and `AGENTS.md` the step-by-step procedure. The workspace files are copied in on every start, so editing a prompt only needs a restart.

## Running it

You need Docker, a GCP project with Vertex AI enabled, a Telegram bot, and a GitLab project with an `api`-scoped access token.

```bash
cp .env.example .env          # fill in Vertex AI, Telegram and GitLab values
mkdir credentials             # put your GCP service-account key here
docker compose up --build
```

Then label an issue `ai-ready` in the target project and watch Telegram.

## Status

A proof of concept, not a production system. It was built to explore how far a small team of agents can take an issue from backlog to reviewable merge request with a human only approving. Notes from the first experiment, where OpenClaw scaffolded and ran a React + FastAPI app with no manual coding, are in [docs/LEARNINGS.md](docs/LEARNINGS.md).
