# Learnings from the first experiment

Before building the GitLab workflow, I ran OpenClaw on its own to see whether it could build and run an app end to end. These are the notes from that run.

## The experiment

OpenClaw scaffolded, coded and started a "Hello World" React (Vite) + FastAPI app with no manual coding. It:

- created the `backend/` and `frontend/` structure
- wrote a FastAPI backend with an `/api/hello` endpoint and a Vite + React frontend
- connected the two through a Vite proxy, working around Docker networking on its own
- started both services and recovered by itself when ports were already in use

| Metric | Value |
|---|---|
| Messages | 131 (36 mine, 95 the agent's) |
| Tool calls | 35 across 7 tool types |
| Average tokens per message | 8.9K |
| Total tokens | ~1.2M |
| Cache hit rate | 50.2% (582K cached) |

Most tool calls (23 of 35) were shell commands: npm, pip, uvicorn and vite.

## Cost

Token use is high by design. A plain "hi" costs about 25K tokens, because every new session loads the system prompt and tool definitions (~10K), the workspace files (`SOUL.md`, `AGENTS.md` and others), skills metadata and session context.

The levers that mattered:

| Setting | Effect |
|---|---|
| `tools.profile` | `minimal` vs `coding`; `coding` is the useful default for engineering work |
| `bootstrapMaxChars` | Limits how much of each workspace file is injected |
| `heartbeat.lightContext` | Cut a heartbeat run from ~100K to 2–5K tokens |
| `contextPruning.mode: "cache-ttl"` | Good caching is the biggest difference between a cheap and an expensive setup |
| `/compact` | Shrinks a long session so later turns cost less; somewhat lossy |

## Security

- OpenClaw is **single-operator by default**: everyone who can message a tool-enabled agent shares its tool authority. For a team, run one instance per developer or put a guarded layer in front.
- A crafted prompt can trick a tool-enabled bot into unsafe actions, so channel allowlists (`tools.elevated.allowFrom.<channel>`) matter.
- **Elevated mode** auto-approves tool calls. Without it, approval IDs expired in about 30 seconds and the agent got stuck retrying, wasting tokens. With it, the human-in-the-loop safety net is gone. That trade-off is why the GitLab version puts the human gate at a different point, before any push, instead of on every tool call.
- Keep secrets in environment variables, outside the agent workspace, and run `openclaw security audit --deep` regularly.

## Setup gotchas

| Issue | Fix |
|---|---|
| `--bind 0.0.0.0` is rejected | Use named bind modes such as `lan` or `auto` |
| Hand-written config fought the tool | Run `openclaw onboard --install-daemon` and adjust from there |
| Control UI blocked on non-loopback hosts | Set `gateway.controlUi.allowedOrigins` |
| New browsers can't connect | Approve once with `openclaw devices approve <id>` |
| "No API key found" with a proxy provider | The key must be set both globally and in each agent's auth profile |

## Takeaways

1. The Markdown files (`SOUL.md`, `AGENTS.md`, skills) are most of the work. When they're right, runs are smooth; when they're vague, you end up reading logs to work out what the agent did.
2. OpenClaw itself is good at helping you refine those files.
3. Cost is the main drawback. A poorly configured setup, or a task the agent lacks the tools or knowledge for, burns tokens fast.
