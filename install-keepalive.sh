#!/usr/bin/env bash
# Install the three-layer keepalive for an already-installed Feishu
# bridge (bridge at ~/workspace/custom-connectors/custom.feishu).
# Idempotent: safe to re-run. All three layers are pure shell — they
# cost zero agent tokens while everything is healthy.
#
#   Layer 1   bin/watchdog.sh via crontab, every minute: service and
#             hang checks, heals in place via ensure-running.sh.
#   Layer 2a  hooks/feishu-bridge-health.sh at 60s: script-level
#             self-heal first; wakes an agent only when the heal fails
#             (5-minute cooldown). Replaces the wake-first health hook.
#   Layer 2b  home-init hook + ~/init.sh: on every sandbox start or
#             rebuild, brings the bridge and the cron watchdog back
#             within about a minute, no agent involved.
#
# Usage: bash install-keepalive.sh   (from a clone of this repo)
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BRIDGE_DIR="$HOME/workspace/custom-connectors/custom.feishu"
HOOKS_DEF_DIR="$HOME/hooks/definitions"
HOOKS_SCRIPT_DIR="$HOME/hooks/scripts"

if [ ! -f "$BRIDGE_DIR/bin/ensure-running.sh" ]; then
    echo "ERROR: $BRIDGE_DIR/bin/ensure-running.sh not found; install the bridge first (bash install.sh)" >&2
    exit 1
fi
chmod +x "$BRIDGE_DIR/bin/ensure-running.sh"
mkdir -p "$HOOKS_DEF_DIR" "$HOOKS_SCRIPT_DIR" "$BRIDGE_DIR/state/logs"

echo "== 1/4 Layer 1 watchdog =="
cp "$REPO_DIR/bridge/bin/watchdog.sh" "$BRIDGE_DIR/bin/watchdog.sh"
chmod +x "$BRIDGE_DIR/bin/watchdog.sh"
if command -v crontab >/dev/null 2>&1; then
    CRON_LINE="* * * * * $BRIDGE_DIR/bin/watchdog.sh"
    (crontab -l 2>/dev/null | grep -Fv "$BRIDGE_DIR/bin/watchdog.sh"; echo "$CRON_LINE") | crontab -
    echo "cron watchdog registered"
else
    echo "no crontab here; run bin/watchdog.sh from your own scheduler every minute"
fi

echo "== 2/4 Layer 2b boot hook (home-init) =="
cp "$REPO_DIR/hooks/init.sh" "$HOME/init.sh"
chmod 700 "$HOME/init.sh"
cp "$REPO_DIR/hooks/home-init.sh" "$HOOKS_SCRIPT_DIR/home-init.sh"
chmod +x "$HOOKS_SCRIPT_DIR/home-init.sh"
sed "s|__HOME__|$HOME|g" "$REPO_DIR/hooks/home-init.json" > "$HOOKS_DEF_DIR/home-init.json"
echo "home-init hook installed (definition: $HOOKS_DEF_DIR/home-init.json)"

echo "== 3/4 Layer 2a health probe upgrade =="
cp "$REPO_DIR/hooks/feishu-bridge-health.sh" "$HOOKS_SCRIPT_DIR/feishu-bridge-health.sh"
chmod +x "$HOOKS_SCRIPT_DIR/feishu-bridge-health.sh"
if [ -f "$HOOKS_DEF_DIR/feishu-bridge-health.json" ] && command -v jq >/dev/null 2>&1; then
    jq '.poll_interval_secs = 60 | .enabled = true' "$HOOKS_DEF_DIR/feishu-bridge-health.json" > "$HOOKS_DEF_DIR/feishu-bridge-health.json.tmp" \
        && mv "$HOOKS_DEF_DIR/feishu-bridge-health.json.tmp" "$HOOKS_DEF_DIR/feishu-bridge-health.json"
    echo "existing health hook definition set to 60s"
elif [ -f "$REPO_DIR/hooks/feishu-bridge-health.json" ]; then
    sed "s|__HOME__|$HOME|g" "$REPO_DIR/hooks/feishu-bridge-health.json" > "$HOOKS_DEF_DIR/feishu-bridge-health.json"
    echo "health hook definition installed (60s): $HOOKS_DEF_DIR/feishu-bridge-health.json"
else
    echo "no existing health hook definition; register hooks/feishu-bridge-health.sh at 60s in your runtime"
fi

echo "== 4/4 first watchdog pass =="
"$BRIDGE_DIR/bin/watchdog.sh" || true

echo "=== keepalive installed ==="
echo "1. boot hook : $HOME/init.sh + $HOOKS_DEF_DIR/home-init.json"
echo "2. watchdog  : $BRIDGE_DIR/bin/watchdog.sh (cron, every minute)"
echo "3. health    : $HOOKS_SCRIPT_DIR/feishu-bridge-health.sh (60s, self-heal first)"
systemctl is-active feishu-bridge.service 2>/dev/null || true
