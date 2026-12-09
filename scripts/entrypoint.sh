#!/bin/bash
set -e

RESOLVED_GOOGLE_API_KEY="${GOOGLE_API_KEY:-${GEMINI_API_KEY}}"

echo "=== OpenClaw POC — GitLab Issue Agent ==="
echo "Timezone: $(date)"
echo "Node:     $(node --version)"
echo "Python:   $(python3 --version)"
echo "OpenClaw: $(openclaw --version 2>/dev/null || echo 'not found')"
echo "========================================="

# Configure global git identity
git config --global user.email "openclaw-bot@users.noreply.local"
git config --global user.name "OpenClaw Agent"
git config --global credential.helper store

# Store GitLab token for push without prompts
if [ -n "$GITLAB_TOKEN" ] && [ -n "$GITLAB_URL" ]; then
    GITLAB_HOST=$(echo "$GITLAB_URL" | sed 's|https\?://||' | cut -d'/' -f1)
    echo "https://openclaw-agent:${GITLAB_TOKEN}@${GITLAB_HOST}" > "$HOME/.git-credentials"
    chmod 600 "$HOME/.git-credentials"
fi

# First boot
if [ ! -f "$HOME/.openclaw/openclaw.json" ]; then
    echo "[first-boot] No config found. Running onboard..."
    openclaw onboard --install-daemon || true
fi

# Persist critical service env vars in OpenClaw's home-level .env file.
# OpenClaw's background/service runs can miss shell/container env during tool
# execution, but ~/.openclaw/.env is an officially supported source.
mkdir -p "$HOME/.openclaw"
{
    echo "GITLAB_URL=${GITLAB_URL}"
    echo "GITLAB_PROJECT_ID=${GITLAB_PROJECT_ID}"
    echo "GITLAB_TOKEN=${GITLAB_TOKEN}"
    echo "GITLAB_WEBHOOK_SECRET=${GITLAB_WEBHOOK_SECRET}"
    echo "GOOGLE_API_KEY=${RESOLVED_GOOGLE_API_KEY}"
    # Standard GCP env var names — OpenClaw resolves google-vertex via these
    echo "GOOGLE_CLOUD_PROJECT=${VERTEX_AI_PROJECT}"
    echo "GOOGLE_CLOUD_LOCATION=${VERTEX_AI_REGION:-global}"
    echo "TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}"
    echo "TELEGRAM_CHAT_ID=${TELEGRAM_CHAT_ID}"
    echo "TELEGRAM_STATUS_CHAT_ID=${TELEGRAM_STATUS_CHAT_ID:-${TELEGRAM_CHAT_ID}}"
    echo "TELEGRAM_OWNER_ID=${TELEGRAM_OWNER_ID}"
    echo "TELEGRAM_HEARTBEAT_SHOW_OK=${TELEGRAM_HEARTBEAT_SHOW_OK:-true}"
    echo "OPENCLAW_HEARTBEAT_EVERY=${OPENCLAW_HEARTBEAT_EVERY:-10m}"
    echo "OPENCLAW_HEARTBEAT_TIMEOUT_SECONDS=${OPENCLAW_HEARTBEAT_TIMEOUT_SECONDS:-180}"
} > "$HOME/.openclaw/.env"
chmod 600 "$HOME/.openclaw/.env"

echo "[config] Applying settings..."

# Apply the full runtime config in one shot. This avoids CLI calls like
# `openclaw config set ...` and `openclaw agents list --json` from hanging
# during container startup before the gateway is even launched.
python3 - <<'PY'
import json
import os
from pathlib import Path

cfg_path = Path.home() / ".openclaw" / "openclaw.json"
cfg = {}
if cfg_path.exists():
    cfg = json.loads(cfg_path.read_text())

def ensure(obj, key, default):
    if key not in obj or not isinstance(obj[key], type(default)):
        obj[key] = default
    return obj[key]

agents = ensure(cfg, "agents", {})
defaults = ensure(agents, "defaults", {})
gateway = ensure(cfg, "gateway", {})
control_ui = ensure(gateway, "controlUi", {})
tools = ensure(cfg, "tools", {})
elevated = ensure(tools, "elevated", {})
allow_from = ensure(elevated, "allowFrom", {})
env = ensure(cfg, "env", {})
shell_env = ensure(env, "shellEnv", {})
env_vars = ensure(env, "vars", {})
hooks = ensure(cfg, "hooks", {})
plugins = ensure(cfg, "plugins", {})
plugin_entries = ensure(plugins, "entries", {})
channels = ensure(cfg, "channels", {})
telegram = ensure(channels, "telegram", {})
bindings = cfg.setdefault("bindings", [])
agent_list = agents.setdefault("list", [{"id": "main"}])
status_chat_id = os.environ.get("TELEGRAM_STATUS_CHAT_ID") or os.environ.get("TELEGRAM_CHAT_ID")
owner_id = os.environ.get("TELEGRAM_OWNER_ID", "").strip()
if not owner_id:
    raise SystemExit("TELEGRAM_OWNER_ID is required: it is the only Telegram user allowed to talk to the agents.")
heartbeat_every = os.environ.get("OPENCLAW_HEARTBEAT_EVERY", "10m")
heartbeat_timeout = int(os.environ.get("OPENCLAW_HEARTBEAT_TIMEOUT_SECONDS", "180"))
telegram_show_ok = os.environ.get("TELEGRAM_HEARTBEAT_SHOW_OK", "true").lower() in {"1", "true", "yes", "on"}

gateway["bind"] = "auto"
control_ui["allowedOrigins"] = ["http://localhost:18789"]

shell_env["enabled"] = True
shell_env["timeoutMs"] = 15000

for key in ("GITLAB_URL", "GITLAB_PROJECT_ID", "GITLAB_TOKEN", "GITLAB_WEBHOOK_SECRET"):
    value = os.environ.get(key)
    if value:
        env_vars[key] = value

tools["profile"] = "coding"
elevated["enabled"] = True
allow_from["webchat"] = ["*"]
allow_from["telegram"] = ["*"]
allow_from.pop("webhook", None)

defaults["workspace"] = "/home/openclaw/.openclaw/workspace"
model = ensure(defaults, "model", {})
model["primary"] = "google-vertex/gemini-3.1-pro-preview"
models = ensure(defaults, "models", {})
models["google-vertex/gemini-3.1-pro-preview"] = {}
models.pop("google/gemini-3.1-pro-preview", None)
defaults["bootstrapMaxChars"] = 5000
defaults["bootstrapTotalMaxChars"] = 30000
defaults["bootstrapPromptTruncationWarning"] = "once"
defaults["contextInjection"] = "continuation-skip"
defaults["thinkingDefault"] = "low"
subagents = ensure(defaults, "subagents", {})
subagents["allowAgents"] = ["engineer"]
subagents["maxSpawnDepth"] = 2
subagents["runTimeoutSeconds"] = 900

heartbeat = ensure(defaults, "heartbeat", {})
heartbeat["every"] = heartbeat_every
heartbeat["lightContext"] = True
heartbeat["isolatedSession"] = True
heartbeat["target"] = "telegram"
heartbeat["timeoutSeconds"] = heartbeat_timeout
heartbeat["directPolicy"] = "block"

if status_chat_id:
    heartbeat["to"] = status_chat_id

hooks["enabled"] = True
if os.environ.get("GITLAB_WEBHOOK_SECRET"):
    hooks["token"] = os.environ["GITLAB_WEBHOOK_SECRET"]
hooks["path"] = "/hooks"
hooks.pop("maxBodyBytes", None)
hooks.pop("allowedAgentIds", None)
hooks.pop("defaultSessionKey", None)
hooks.pop("allowRequestSessionKey", None)
hooks.pop("allowedSessionKeyPrefixes", None)
hooks.pop("mappings", None)

plugin_entries.setdefault("telegram", {})["enabled"] = True
google_plugin = plugin_entries.setdefault("google", {})
google_config = google_plugin.setdefault("config", {})
google_web_search = google_config.setdefault("webSearch", {})
resolved_google_api_key = os.environ.get("GOOGLE_API_KEY") or os.environ.get("GEMINI_API_KEY")
if resolved_google_api_key:
    google_web_search["apiKey"] = resolved_google_api_key
auth = ensure(cfg, "auth", {})
auth_profiles = ensure(auth, "profiles", {})
auth_profiles.pop("google:default", None)
auth.pop("order", None)
telegram["enabled"] = True
telegram["dmPolicy"] = "allowlist"
telegram["allowFrom"] = [f"tg:{owner_id}"]
telegram["groupPolicy"] = "allowlist"
telegram["groupAllowFrom"] = [f"tg:{owner_id}"]
if status_chat_id:
    telegram["defaultTo"] = status_chat_id
groups = ensure(telegram, "groups", {})
if status_chat_id:
    group_cfg = ensure(groups, status_chat_id, {})
    group_cfg["enabled"] = True
    group_cfg["groupPolicy"] = "allowlist"
    group_cfg["allowFrom"] = [f"tg:{owner_id}"]
    group_cfg["requireMention"] = False
telegram.pop("streamMode", None)
if "streaming" in telegram and not isinstance(telegram["streaming"], dict):
    telegram["streaming"] = {}
streaming = ensure(telegram, "streaming", {})
streaming["mode"] = "off"
telegram_heartbeat = ensure(telegram, "heartbeat", {})
telegram_heartbeat["showOk"] = telegram_show_ok
telegram_heartbeat["showAlerts"] = True

telegram_bot_token = os.environ.get("TELEGRAM_BOT_TOKEN")
if telegram_bot_token:
    telegram["botToken"] = telegram_bot_token

if not any(
    isinstance(binding, dict)
    and binding.get("type") == "route"
    and binding.get("agentId") == "main"
    and isinstance(binding.get("match"), dict)
    and binding["match"].get("channel") == "telegram"
    for binding in bindings
):
    bindings.append({
        "type": "route",
        "agentId": "main",
        "match": {"channel": "telegram"},
    })

def ensure_agent(agent_id, workspace):
    agent_dir = f"/home/openclaw/.openclaw/agents/{agent_id}/agent"
    for entry in agent_list:
        if isinstance(entry, dict) and entry.get("id") == agent_id:
            entry["name"] = agent_id
            entry["workspace"] = workspace
            entry["agentDir"] = agent_dir
            entry["model"] = "google-vertex/gemini-3.1-pro-preview"
            entry["thinkingDefault"] = "medium" if agent_id in {"engineer", "qa"} else "low"
            entry["reasoningDefault"] = "off"
            if agent_id == "engineer":
                entry["subagents"] = {"allowAgents": ["qa"]}
            return
    entry = {
        "id": agent_id,
        "name": agent_id,
        "workspace": workspace,
        "agentDir": agent_dir,
        "model": "google-vertex/gemini-3.1-pro-preview",
        "thinkingDefault": "medium" if agent_id in {"engineer", "qa"} else "low",
        "reasoningDefault": "off",
    }
    if agent_id == "engineer":
        entry["subagents"] = {"allowAgents": ["qa"]}
    agent_list.append(entry)

for entry in agent_list:
    if isinstance(entry, dict) and entry.get("id") == "main":
        entry["thinkingDefault"] = "low"
        entry["reasoningDefault"] = "off"
        break

ensure_agent("engineer", "/home/openclaw/.openclaw/workspace-engineer")
ensure_agent("qa", "/home/openclaw/.openclaw/workspace-qa")

cfg_path.write_text(json.dumps(cfg, indent=2) + "\n")
PY

echo "[config] Model: google-vertex/gemini-3.1-pro-preview"
if [ -n "$TELEGRAM_BOT_TOKEN" ] && [ -n "$TELEGRAM_CHAT_ID" ]; then
    echo "[config] Telegram routed to main (CEO) agent"
fi
echo "[config] CEO heartbeat: every ${OPENCLAW_HEARTBEAT_EVERY:-10m}, isolated session, Telegram delivery"

# ── Engineer agent ─────────────────────────────────────────────────────────
ENGINEER_WORKSPACE="$HOME/.openclaw/workspace-engineer"
ENGINEER_AGENT_DIR="$HOME/.openclaw/agents/engineer/agent"
mkdir -p "$ENGINEER_WORKSPACE" "$ENGINEER_AGENT_DIR"
echo "[agents] Engineer agent ready."

# ── QA agent ───────────────────────────────────────────────────────────────
QA_WORKSPACE="$HOME/.openclaw/workspace-qa"
QA_AGENT_DIR="$HOME/.openclaw/agents/qa/agent"
mkdir -p "$QA_WORKSPACE" "$QA_AGENT_DIR"
echo "[agents] QA agent ready."

# ── Apply workspace files (always, picks up changes on restart) ─────────────
if [ -d /opt/openclaw-seed-ceo ]; then
    echo "[seed] Applying CEO workspace files..."
    mkdir -p "$HOME/.openclaw/workspace"
    cp -f /opt/openclaw-seed-ceo/SOUL.md    "$HOME/.openclaw/workspace/SOUL.md"    2>/dev/null || true
    cp -f /opt/openclaw-seed-ceo/AGENTS.md  "$HOME/.openclaw/workspace/AGENTS.md"  2>/dev/null || true
    cp -f /opt/openclaw-seed-ceo/HEARTBEAT.md "$HOME/.openclaw/workspace/HEARTBEAT.md" 2>/dev/null || true
fi

if [ -d /opt/openclaw-seed-engineer ]; then
    echo "[seed] Applying Engineer workspace files..."
    mkdir -p "$ENGINEER_WORKSPACE"
    cp -f /opt/openclaw-seed-engineer/SOUL.md   "$ENGINEER_WORKSPACE/SOUL.md"   2>/dev/null || true
    cp -f /opt/openclaw-seed-engineer/AGENTS.md "$ENGINEER_WORKSPACE/AGENTS.md" 2>/dev/null || true
fi

if [ -d /opt/openclaw-seed-qa ]; then
    echo "[seed] Applying QA workspace files..."
    mkdir -p "$QA_WORKSPACE"
    cp -f /opt/openclaw-seed-qa/SOUL.md   "$QA_WORKSPACE/SOUL.md"   2>/dev/null || true
    cp -f /opt/openclaw-seed-qa/AGENTS.md "$QA_WORKSPACE/AGENTS.md" 2>/dev/null || true
fi

# Clear stale agent auth profiles so model/provider auth resolves from env and
# gateway config instead of old on-disk Google entries.
for AGENT_DIR in \
    "$HOME/.openclaw/agents/main/agent" \
    "$HOME/.openclaw/agents/engineer/agent" \
    "$HOME/.openclaw/agents/qa/agent"; do
    AP="$AGENT_DIR/auth-profiles.json"
    python3 - "$AP" <<'PY'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
data = {"version": 1, "profiles": {}, "lastGood": {}, "usageStats": {}}
if path.exists():
    try:
        data = json.loads(path.read_text())
    except Exception:
        pass
data["profiles"] = {}
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text(json.dumps(data, indent=2) + "\n")
PY
done

export GOOGLE_API_KEY="${RESOLVED_GOOGLE_API_KEY}"
unset GEMINI_API_KEY
unset GOOGLE_CLOUD_API_KEY

echo "[start] Launching OpenClaw gateway on port 18789..."
exec openclaw gateway --bind auto --port 18789
