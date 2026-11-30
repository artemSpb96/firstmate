#!/usr/bin/env bash
# S2: the launcher LEADS its process group (foreground job under job control),
# where a bare setsid() returns EPERM; the perl fallback must fork first.
set -u
unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_SESSION
SESSION=$(bin/fm-herdr-lab.sh name s2fork) || exit 1
echo "lab session: $SESSION"
bin/fm-herdr-lab.sh prepare "$SESSION" || exit 1
trap 'bin/fm-herdr-lab.sh teardown "$SESSION" && echo "teardown: $SESSION removed, fleet tripwire intact"' EXIT
. bin/fm-backend.sh; fm_backend_source herdr || exit 1
echo "control: bare POSIX::setsid from a group leader -> $(set -m; perl -MPOSIX -e 'print getpgrp()==$$ ? "group leader; " : "not leader; "; print defined(POSIX::setsid()) ? "setsid ok" : "setsid failed: $!"')"
set -m
start=$(date +%s)
HERDR_SESSION="$SESSION" fm_backend_herdr_session_leader herdr server --session "$SESSION" </dev/null >/dev/null 2>&1
rc=$?
set +m
echo "fm_backend_herdr_session_leader (foreground, group leader) returned rc=$rc after $(( $(date +%s) - start ))s while the server keeps running"
for i in $(seq 1 25); do
  r=$(fm_backend_herdr_cli "$SESSION" status --json 2>/dev/null | jq -r '.server.running // false'); [ "$r" = true ] && break; sleep 0.2
done
echo "herdr status: $(fm_backend_herdr_cli "$SESSION" status --json | jq -c '{running:.server.running, detached_server_daemon:.server.capabilities.detached_server_daemon}')"
PID=$(pgrep -f "herdr server --session $SESSION\$" | head -1)
python3 -c 'import os,sys;p=int(sys.argv[1]);print(f"server pid={p} pgid={os.getpgid(p)} sid={os.getsid(p)} leads_own_session={os.getsid(p)==p}")' "$PID"
