#!/bin/bash
# ~/init.sh — platform home-init hook body: runs once on every sandbox
# start / rebuild (driven by the home-init hook, see home-init.sh).
# Installed to $HOME/init.sh (mode 700) by install-keepalive.sh.
set -euo pipefail

# HOME hardening: if platform runs init as root with HOME=/root, fall back to /home/hatch.
if [ ! -d "${HOME:-}/workspace/custom-connectors/custom.feishu" ] && [ -d /home/hatch/workspace/custom-connectors/custom.feishu ]; then
    export HOME=/home/hatch
fi

BRIDGE_DIR="$HOME/workspace/custom-connectors/custom.feishu"

# 1. Bring the bridge up (regenerates proxy.env, restores the systemd unit).
if [ -f "$BRIDGE_DIR/bin/ensure-running.sh" ]; then
    bash "$BRIDGE_DIR/bin/ensure-running.sh" || true
fi

# 2. Restore the 1-minute cron watchdog (if crontab exists here).
if command -v crontab >/dev/null 2>&1; then
    CRON_LINE="* * * * * $BRIDGE_DIR/bin/watchdog.sh"
    (crontab -l 2>/dev/null | grep -Fv "$BRIDGE_DIR/bin/watchdog.sh"; echo "$CRON_LINE") | crontab - || true
fi

# 3. One watchdog pass right away as a final check.
if [ -x "$BRIDGE_DIR/bin/watchdog.sh" ]; then
    "$BRIDGE_DIR/bin/watchdog.sh" || true
fi
