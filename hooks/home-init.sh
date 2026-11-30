#!/bin/bash
# Layer 2b boot hook script: polls every 60s but runs ~/init.sh exactly
# once per sandbox boot (marker under /run, which the platform wipes on
# rebuild). Always returns silent — this layer costs zero agent tokens.
set -e
umask 077
source "${HATCH_HOOK_RUNTIME:?}"
[[ "${HATCH_HOOK_DRY_RUN:-0}" == 1 ]] && silent "dry-run"
[[ -x $HOME/init.sh ]] || silent "waiting for init.sh"
mkdir -p /run/hatch-home-init
exec 9>/run/hatch-home-init/lock
flock -n 9 || silent "running"
[[ ! -e /run/hatch-home-init/started ]] || silent "already run"
cd "$HOME"
{
    touch /run/hatch-home-init/started
    printf '\n[%s] init started\n' "$(date -Is)"
    /bin/bash ./init.sh 9>&- </dev/null && rc=0 || rc=$?
    printf '[%s] init exited: %s\n' "$(date -Is)" "$rc"
} >>/tmp/home-init.log 2>&1
silent "already run"
