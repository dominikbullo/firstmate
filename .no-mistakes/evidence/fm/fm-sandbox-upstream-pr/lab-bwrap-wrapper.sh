#!/usr/bin/env bash
# Lab bubblewrap wrapper implementing the firstmate wrapper contract.
set -u
log=${LAB_WRAP_LOG:-/dev/null}
{ printf 'CALL'; for a in "$@"; do printf ' [%s]' "$a"; done; printf '\n'; } >> "$log"
profile= wt= helper= dry=0; binds=(); envs=()
while [ $# -gt 0 ]; do
  case $1 in
    --profile) profile=$2; shift 2 ;;
    --worktree) wt=$2; shift 2 ;;
    --rw) binds+=(--bind "$2" "$2"); shift 2 ;;
    --rw-create) [ -e "$2" ] || : > "$2"; binds+=(--bind "$2" "$2"); shift 2 ;;
    --ro) binds+=(--ro-bind "$2" "$2"); shift 2 ;;
    --env) envs+=("$2"); shift 2 ;;
    --host-helper) helper=$2; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --) shift; break ;;
    *) echo "worker-sandbox: unknown option $1" >&2; exit 2 ;;
  esac
done
case $profile in lab) ;; *) echo "worker-sandbox: unknown profile '$profile'" >&2; exit 2 ;; esac
[ "$dry" = 1 ] && exit 0
hp=; [ -n "$helper" ] && { "$helper" & hp=$!; }
bwrap --die-with-parent --unshare-pid --dev /dev --proc /proc \
  --ro-bind /nix /nix --ro-bind /etc /etc --ro-bind /run /run --ro-bind /bin /bin --ro-bind-try /usr /usr \
  --tmpfs /tmp --tmpfs "$HOME" --bind-try "$HOME/.omp" "$HOME/.omp" \
  --bind "$wt" "$wt" "${binds[@]}" --chdir "$wt" "$@"
rc=$?; [ -n "$hp" ] && kill "$hp" 2>/dev/null; exit $rc
