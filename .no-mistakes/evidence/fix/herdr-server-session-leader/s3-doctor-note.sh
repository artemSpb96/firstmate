#!/usr/bin/env bash
# S3/S4/S5: real herdr lab servers (one plain child launch like the pre-change
# adapter, one via the changed fm_backend_herdr_server_ensure), read by the real
# bin/fm-remote-doctor.sh (check mode, disposable HOME) through a read-only shim
# that maps the doctor's fm-remote* session name onto the lab session.
set -u
REAL_HOME=$HOME REAL_HERDR=$(command -v herdr)
unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH HERDR_SESSION
LAB=$(mktemp -d /tmp/fmdoc.XXXXXX); mkdir -p "$LAB/home" "$LAB/shim"
A=$(bin/fm-herdr-lab.sh name plainchild); B=$(bin/fm-herdr-lab.sh name ensured)
cleanup() {
  for s in "$A" "$B"; do bin/fm-herdr-lab.sh teardown "$s" && echo "teardown: $s removed, fleet tripwire intact"; done
  echo "shim refusals (must be only non-read-only calls, if any):"; cat "$LAB/refused" 2>/dev/null || echo "  none"
  rm -rf "$LAB"
}
trap cleanup EXIT
cat > "$LAB/shim/herdr" <<SHIM
#!/usr/bin/env bash
# read-only shim: route every --session to \$FM_SHIM_SESSION; refuse any non-read call
args=(); skip=0
for a in "\$@"; do
  if [ \$skip = 1 ]; then args+=("\$FM_SHIM_SESSION"); skip=0; continue; fi
  [ "\$a" = --session ] && skip=1
  args+=("\$a")
done
case "\${1:-} \${2:-}" in
  "status "*|"--version "*|"-V "*|*" list"|*" get") ;;
  *) echo "\$*" >> "$LAB/refused"; echo "shim: refused non-read-only herdr call" >&2; exit 1 ;;
esac
HOME="$REAL_HOME" HERDR_SESSION="\$FM_SHIM_SESSION" exec "$REAL_HERDR" "\${args[@]}"
SHIM
chmod +x "$LAB/shim/herdr"
bin/fm-herdr-lab.sh provision "$A" || exit 1                     # plain background child (pre-change launch shape)
bin/fm-herdr-lab.sh prepare "$B" || exit 1
( . bin/fm-backend.sh; fm_backend_source herdr; fm_backend_herdr_server_ensure "$B" ) || exit 1   # changed launch
for s in "$A" "$B"; do echo "$s detached_server_daemon=$(herdr status --json --session "$s" | jq -c '.server.capabilities.detached_server_daemon')"; done

doc() { # <session> <platform> <PATH>
  env -u FM_HOME -u FM_ROOT_OVERRIDE HOME="$LAB/home" FM_SHIM_SESSION="$1" FM_REMOTE_JOB_PLATFORM_OVERRIDE="$2" PATH="$3" \
    bash bin/fm-remote-doctor.sh --backend herdr 2>&1; echo "exit=$?"
}
FULLPATH="$LAB/shim:$PATH"
for plat in linux darwin; do
  doc "$A" $plat "$FULLPATH" > "$LAB/A-$plat.out"; doc "$B" $plat "$FULLPATH" > "$LAB/B-$plat.out"
  echo "===== platform=$plat, server A ($A: plain child) - herdr lines and exit ====="
  grep -E '^(check herdr|action: herdr|exit=)' "$LAB/A-$plat.out"
  echo "===== platform=$plat, server B ($B: Firstmate server_ensure) - herdr lines and exit ====="
  grep -E '^(check herdr|action: herdr|exit=)' "$LAB/B-$plat.out"
  echo "----- diff A vs B (full doctor output; only the note may differ) -----"
  diff <(sed "s/$A/<lab>/g" "$LAB/A-$plat.out") <(sed "s/$B/<lab>/g" "$LAB/B-$plat.out")
  echo "gaps A: $(grep -cE '^check [^=]+=(fixable|human):' "$LAB/A-$plat.out")  gaps B: $(grep -cE '^check [^=]+=(fixable|human):' "$LAB/B-$plat.out")"
done
cp "$LAB/A-linux.out" "$LAB/A-darwin.out" "$LAB/B-linux.out" "$EVDIR/" 2>/dev/null
# S5 input: the same note-bearing server with required tools absent from PATH
doc "$A" linux "$LAB/shim:/usr/bin:/bin:$(dirname "$REAL_HERDR")" > "$EVDIR/A-linux-missing-tool.out"
echo "===== S5 input: server A, linux, tasks-axi/treehouse absent from PATH ====="
grep -E '^(required|check [^=]+=(fixable|human|note)|action:|error:|exit=)' "$EVDIR/A-linux-missing-tool.out"
