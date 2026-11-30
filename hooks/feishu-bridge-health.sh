#!/usr/bin/env bash
# Layer 2a health probe (upgraded): poll every 60s. When the bridge is
# down, heal IN THE SCRIPT first via ensure-running.sh (zero agent
# tokens); wake an agent only when the script-level heal also fails
# (5-minute wake cooldown). Healthy polls stay silent.
set -euo pipefail
source "${HATCH_HOOK_RUNTIME:?}"

# HOME hardening: if platform runs hook with HOME=/root, fall back to /home/hatch.
if [ ! -d "${HOME:-}/workspace/custom-connectors/custom.feishu" ] && [ -d /home/hatch/workspace/custom-connectors/custom.feishu ]; then
    export HOME=/home/hatch
fi

BRIDGE_DIR="$HOME/workspace/custom-connectors/custom.feishu"
SERVICE="${FEISHU_HEALTH_SERVICE:-feishu-bridge.service}"
UNIT_DST="${FEISHU_HEALTH_UNIT:-/etc/systemd/system/feishu-bridge.service}"
STATE_DIR="${FEISHU_HEALTH_STATE_DIR:-$HOME/hooks/state/feishu-bridge-health}"
WAKE_COOLDOWN_SECS=300

mkdir -p "$STATE_DIR"

check_ok() {
    [ -f "$UNIT_DST" ] && systemctl is-active -q "$SERVICE" 2>/dev/null
}

if check_ok; then
    if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ]; then
        rm -f "$STATE_DIR/last_wake"
    fi
    silent "feishu bridge healthy"
    exit 0
fi

# Down: try the zero-token script heal first (never on dry runs).
if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ] && [ -f "$BRIDGE_DIR/bin/ensure-running.sh" ]; then
    bash "$BRIDGE_DIR/bin/ensure-running.sh" >/dev/null 2>&1 || true
    sleep 2
    if check_ok; then
        rm -f "$STATE_DIR/last_wake"
        silent "feishu bridge self-healed"
        exit 0
    fi
fi

# Heal failed: wake an agent, at most once per cooldown window.
now=$(date +%s)
if [ -f "$STATE_DIR/last_wake" ]; then
    last_wake=$(cat "$STATE_DIR/last_wake")
    case "$last_wake" in ''|*[!0-9]*) last_wake=0;; esac
    if [ $(( now - last_wake )) -lt "$WAKE_COOLDOWN_SECS" ]; then
        silent "feishu bridge down, wake cooldown active"
        exit 0
    fi
fi

payload=$(jq -cn --argjson unit_missing "$([ -f "$UNIT_DST" ] && echo 0 || echo 1)" \
    '{unit_missing:$unit_missing, self_heal_failed:true}')
if [ "${HATCH_HOOK_DRY_RUN:-0}" != "1" ]; then
    printf '%s' "$now" > "$STATE_DIR/last_wake"
fi
wake "feishu bridge self-heal failed, agent intervention needed" "$payload"
exit 0
