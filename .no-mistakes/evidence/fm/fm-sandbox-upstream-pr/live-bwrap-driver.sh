#!/usr/bin/env bash
# Drives the real bin/fm-spawn.sh with a REAL bubblewrap operator wrapper, then
# executes the emitted pane launch text in bash so the worker really runs under bwrap.
set -u
ROOT={run-worktree}
cd "$ROOT"
. tests/fixtures.sh
T=$(mktemp -d /tmp/fm-sbx-live.XXXXXX)
home=$T/home; proj=$T/project; wt=$T/wt; id=sbx-live-a1
fakebin=$(fm_test_make_spawn_fakebin "$T/fake" claude)
# omp stand-in for the agent CLI only (the subject is the wrapper seam): it probes isolation.
cat > "$fakebin/omp" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in models) echo '{"models":[]}'; exit 0;; esac
echo "WORKER pwd=$(pwd) FM_TASK_ID=${FM_TASK_ID:-unset}"
if ls "$PROBE_STATE" >/dev/null 2>&1; then echo "LEAK: fleet state/ visible"; else echo "ISOLATED: fleet state/ not visible"; fi
if cat "$PROBE_SECRET" >/dev/null 2>&1; then echo "LEAK: owner secret readable"; else echo "ISOLATED: owner secret not readable"; fi
if touch "$PROBE_WT/worker-wrote" 2>/dev/null; then echo "OK: worktree writable"; else echo "FAIL: worktree not writable"; fi
SH
chmod +x "$fakebin/omp"
# Operator-supplied wrapper hook implementing the documented contract with real bwrap.
cat > "$T/worker-sandbox" <<'SH'
#!/usr/bin/env bash
echo "WRAPPER argv: $*" >> "$WRAP_LOG"
args=(--die-with-parent --dev /dev --proc /proc --tmpfs /tmp --ro-bind /nix /nix --ro-bind /etc /etc --ro-bind /run /run)
for d in /bin /usr /lib /lib64; do [ -e $d ] && args+=(--ro-bind $d $d); done
dry=0; profile=
while [ $# -gt 0 ]; do case "$1" in
  --profile) profile=$2; shift 2;;
  --worktree) args+=(--bind "$2" "$2" --chdir "$2"); shift 2;;
  --rw) mkdir -p "$2" 2>/dev/null || true; args+=(--bind "$2" "$2"); shift 2;;
  --rw-create) [ -e "$2" ] || : > "$2"; args+=(--bind "$2" "$2"); shift 2;;
  --ro) args+=(--ro-bind "$2" "$2"); shift 2;;
  --env) shift 2;;
  --host-helper) helper=$2; shift 2;;
  --dry-run) dry=1; shift;;
  --) shift; break;;
  *) echo "unknown flag $1" >&2; exit 2;;
esac; done
[ "$profile" = strict ] || { echo "unknown profile $profile" >&2; exit 3; }
[ $dry = 1 ] && exit 0
"$helper" & hp=$!
bwrap "${args[@]}" -- "$@"; rc=$?
kill $hp 2>/dev/null; exit $rc
SH
chmod +x "$T/worker-sandbox"
fm_test_spawn_home "$home" omp
fm_git_worktree "$proj" "$wt" wt-live
fm_test_spawn_brief "$home" "$id"
echo "owner-credential" > "$T/secret"
printf '%s\n' "wrapper=$T/worker-sandbox" 'enforce=on' 'project:project=strict' > "$home/config/sandbox"
export WRAP_LOG=$T/wrap.log
echo "### config/sandbox"; cat "$home/config/sandbox"
echo "### spawn (real bin/fm-spawn.sh)"
( unset DISABLE_AUTOUPDATER TRACEPARENT LAVISH_AXI_HOST LAVISH_AXI_PORT
  FM_FAKE_LAUNCH_LOG=$T/launch.log FM_FAKE_PANE_LOG=$T/pane.log fm_test_run_spawn "$home" "$wt" "$fakebin" "$id" "$proj" --scout --harness omp ); echo "spawn exit $?"
echo "### task record sandbox field: $(grep '^sandbox=' "$home/state/$id.meta")"
echo "### executing pane launch text in bash (real bwrap)"
PROBE_STATE=$home/state PROBE_SECRET=$T/secret PROBE_WT=$wt PATH="$fakebin:$PATH" timeout 60 bash -c "$(cat "$T/launch.log")" 2>&1 | grep -E "WORKER|LEAK|ISOLATED|OK:|FAIL:|rror" ; echo "launch exit ${PIPESTATUS[0]}"
echo "### wrapper calls"; sed "s#$T#\$T#g" "$WRAP_LOG" | cut -c1-400
echo "### worktree file written by sandboxed worker: $(ls "$wt"/worker-wrote 2>/dev/null)"
echo "### refusal: wrapper missing under enforce=on"
printf '%s\n' "wrapper=$T/no-such-wrapper" 'enforce=on' 'project:project=strict' > "$home/config/sandbox"
fm_test_spawn_brief "$home" sbx-live-b2
( unset DISABLE_AUTOUPDATER; FM_FAKE_LAUNCH_LOG=$T/launch2.log fm_test_run_spawn "$home" "$wt" "$fakebin" sbx-live-b2 "$proj" --scout --harness omp ) | sed "s#$T#\$T#g"; echo "spawn exit ${PIPESTATUS[0]}; record exists: $([ -e "$home/state/sbx-live-b2.meta" ] && echo yes || echo no); launched: $([ -s "$T/launch2.log" ] && echo yes || echo no)"
rm -rf "$T"
