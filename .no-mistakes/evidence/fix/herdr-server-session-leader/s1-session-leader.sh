#!/usr/bin/env bash
# S1/S2: start a fresh fm-lab-* Herdr server through Firstmate's
# fm_backend_herdr_server_ensure and read what the real herdr reports.
# usage: s1-session-leader.sh <label> [jobcontrol]
set -u
ROOT=$PWD
unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_SESSION
SESSION=$(bin/fm-herdr-lab.sh name "$1") || exit 1
echo "lab session: $SESSION"
bin/fm-herdr-lab.sh prepare "$SESSION" || exit 1
trap 'bin/fm-herdr-lab.sh teardown "$SESSION" && echo "teardown: $SESSION removed, fleet tripwire intact"' EXIT
. bin/fm-backend.sh; fm_backend_source herdr || exit 1
if [ "${2:-}" = jobcontrol ]; then
  set -m   # job control: each background job gets its own process group, so the launcher leads its group
  echo "caller: job control ON (background launcher is its own process-group leader)"
else
  echo "caller: job control OFF (launcher shares the caller's process group)"
fi
echo "caller pid=$$ pgid=$(ps -o pgid= -p $$ | tr -d ' ') sid(getsid)=$(python3 -c 'import os,sys;print(os.getsid(int(sys.argv[1])))' $$)"
fm_backend_herdr_server_ensure "$SESSION"; echo "fm_backend_herdr_server_ensure rc=$?"
set +m
STATUS=$(fm_backend_herdr_cli "$SESSION" status --json)
echo "herdr status: $(printf '%s' "$STATUS" | jq -c '{running:.server.running, capabilities:.server.capabilities}')"
PID=$(pgrep -f "herdr server --session $SESSION\$" | head -1)
python3 - "$PID" <<'PY'
import os, sys
pid = int(sys.argv[1])
print(f"server pid={pid} pgid={os.getpgid(pid)} sid={os.getsid(pid)} leads_own_session={os.getsid(pid)==pid}")
PY
ps -o pid,ppid,pgid,command -p "$PID"
