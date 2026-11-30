#!/usr/bin/env bash
# Layer 1 watchdog: run every minute from cron. Checks the bridge service
# and its recent logs for a hang; heals in place via ensure-running.sh.
# Pure shell: zero agent tokens. Safe to run repeatedly.
set -euo pipefail

# HOME hardening: if cron/platform runs with HOME=/root, fall back to /home/hatch.
if [ ! -d "${HOME:-}/workspace/custom-connectors/custom.feishu" ] && [ -d /home/hatch/workspace/custom-connectors/custom.feishu ]; then
    export HOME=/home/hatch
fi

BRIDGE_DIR="$HOME/workspace/custom-connectors/custom.feishu"
LOG_FILE="$BRIDGE_DIR/state/logs/watchdog.log"
LOCK_DIR="/tmp/feishu-bridge-watchdog.lock"
SERVICE="feishu-bridge.service"
UNIT_DST="/etc/systemd/system/feishu-bridge.service"

mkdir -p "$(dirname "$LOG_FILE")"

# Atomic mkdir single-instance lock (avoids flock fd inheritance issues).
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    if [ -d "$LOCK_DIR" ]; then
        lock_age=$(( $(date +%s) - $(stat -c %Y "$LOCK_DIR" 2>/dev/null || echo 0) ))
        if [ "$lock_age" -gt 300 ]; then
            rm -rf "$LOCK_DIR"
            mkdir "$LOCK_DIR" 2>/dev/null || exit 0
        else
            exit 0
        fi
    else
        exit 0
    fi
fi
trap 'rm -rf "$LOCK_DIR"' EXIT

log() {
    printf '[%s] %s\n' "$(date -Is)" "$*" >> "$LOG_FILE"
}

# 1. Unit file present and service active?
need_heal=0
if command -v systemctl >/dev/null 2>&1; then
    if [ ! -f "$UNIT_DST" ]; then
        log "unit missing -> heal"
        need_heal=1
    elif ! systemctl is-active -q "$SERVICE" 2>/dev/null; then
        log "service inactive -> heal"
        need_heal=1
    else
        # 2. Hang detection: many connection errors and zero successes in
        # the last 5 minutes of journal means the long connection is wedged.
        err_cnt=$(journalctl -u "$SERVICE" --since "5 minutes ago" --no-pager 2>/dev/null | grep -ciE '(ConnectionClosed|TimeoutError|ProxyError|SSLEOFError|reconnect failed|disconnected)' || true)
        ok_cnt=$(journalctl -u "$SERVICE" --since "5 minutes ago" --no-pager 2>/dev/null | grep -ciE '(connected|heartbeat|poll ok|received|ws.*open)' || true)
        if [ "${err_cnt:-0}" -ge 8 ] && [ "${ok_cnt:-0}" -eq 0 ]; then
            log "detected suspected hang (err=$err_cnt, ok=$ok_cnt) -> restart"
            systemctl restart "$SERVICE" >> "$LOG_FILE" 2>&1 || need_heal=1
        fi
    fi
else
    if ! pgrep -f '[b]ridge\.py' >/dev/null 2>&1; then
        log "bridge.py process missing (no systemd) -> start"
        nohup "$BRIDGE_DIR/.venv/bin/python" "$BRIDGE_DIR/bin/bridge.py" >> "$BRIDGE_DIR/state/logs/bridge-manual.log" 2>&1 &
    fi
fi

if [ "$need_heal" -eq 1 ]; then
    if bash "$BRIDGE_DIR/bin/ensure-running.sh" >> "$LOG_FILE" 2>&1; then
        log "ensure-running.sh ok"
    else
        log "ensure-running.sh failed (rc=$?)"
    fi
fi

# 3. Trim oversized logs (keep the last 10 MB).
for lf in "$LOG_FILE" /tmp/home-init.log; do
    if [ -f "$lf" ]; then
        sz=$(stat -c %s "$lf" 2>/dev/null || echo 0)
        if [ "$sz" -gt 10485760 ]; then
            tail -c 10485760 "$lf" | sed '1d' > "${lf}.tmp" && mv "${lf}.tmp" "$lf"
        fi
    fi
done
