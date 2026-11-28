#!/usr/bin/env bash
# End-to-end lab drive for issue #8782: real bin/fm-merge-local.sh piped (hiding
# its refusal) then real bin/fm-teardown.sh, in a disposable marked lab home.
# Usage: e2e-refused-merge-teardown.sh <repo-root> <label>
set -u
ROOT=$1; LABEL=$2
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")
trap 'rm -rf "$LAB"' EXIT
"$ROOT/bin/fm-lab-home.sh" create "$LAB/home" >/dev/null
H="$LAB/home"; ST="$H/state"; P="$LAB/project"; WT="$LAB/wt"; ID=task-x1; META="$ST/$ID.meta"
export GIT_AUTHOR_NAME=lab GIT_AUTHOR_EMAIL=lab@example.invalid GIT_COMMITTER_NAME=lab GIT_COMMITTER_EMAIL=lab@example.invalid
mkdir -p "$H/bin" "$LAB/fakebin"
printf '#!/bin/sh\nexit 0\n' > "$H/bin/fm-guard.sh"; chmod +x "$H/bin/fm-guard.sh"
# External-boundary stubs only (worktree pool, tmux windows, GitHub).
for t in treehouse tmux; do printf '#!/bin/sh\nexit 0\n' > "$LAB/fakebin/$t"; done
printf '#!/bin/sh\ncase "$1 $2" in "pr list") echo "count: 0"; echo "pull_requests[]: []";; "pr view") exit 1;; esac\nexit 0\n' > "$LAB/fakebin/gh-axi"
cp "$LAB/fakebin/gh-axi" "$LAB/fakebin/gh"; chmod +x "$LAB/fakebin"/*
git init -q -b main "$P"; git -C "$P" commit -q --allow-empty -m init
git -C "$P" worktree add -q -b fm/$ID "$WT"
echo fix > "$WT/fix.txt"; git -C "$WT" add fix.txt; git -C "$WT" commit -q -m "finished fix"
# Task branch published only to a fork (the issue's local-only case).
git init -q --bare "$LAB/fork.git"; git -C "$P" remote add fork "$LAB/fork.git"
git -C "$WT" push -q fork fm/$ID; git -C "$P" fetch -q fork
printf 'window=firstmate:fm-%s\nendpoint_task_id=%s\nkind=ship\nmode=local-only\nbranch=fm/%s\nproject=%s\nworktree=%s\nspawn_gen=lab-1\n' \
  "$ID" "$ID" "$ID" "$P" "$WT" > "$META"
( . "$ROOT/bin/fm-dod-lib.sh"; FM_HOME="$H" fm_dod_accept_ship_done ship local-only "$WT" "$P" \
  "done [at=1790000000]: ready in branch fm/$ID" "$ST" "$ID" "$META" ) >/dev/null 2>&1 || echo "!! done not recorded"
run() { env -u NO_MISTAKES_GATE -u FM_GATE_REFUSE_BYPASS -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE -u FM_PROJECTS_OVERRIDE \
  FM_HOME="$H" FM_ROOT_OVERRIDE="$H" PATH="$LAB/fakebin:$PATH" "$@"; }
td() { run env FM_ROOT_OVERRIDE="$ROOT" "$ROOT/bin/fm-teardown.sh" "$@"; }
echo "=== [$LABEL] scenario A: default diverged, merge refused but hidden by a pipe, then teardown"
git -C "$P" commit -q --allow-empty -m "diverged default"
echo '$ bin/fm-merge-local.sh task-x1 2>&1 | tail -n1 ; bin/fm-teardown.sh task-x1'
run bash "$ROOT/bin/fm-merge-local.sh" $ID 2>&1 | tail -n1; echo "(pipeline status: ${PIPESTATUS[1]} - refusal hidden)"
echo "meta record: $(grep '^last_merge_attempt=' "$META" || echo '<none>')"
cp -a "$LAB" "$LAB.snap"  # keep a copy for the --force scenario
td $ID; rc=$?; echo "teardown exit=$rc"; echo "task meta still present: $([ -f "$META" ] && echo yes || echo no)"
echo "work on main: $(git -C "$P" log --oneline main | grep -c 'finished fix')"
[ -f "$META" ] || { rm -rf "$LAB.snap"; exit 0; }
echo "=== [$LABEL] scenario B: restore default, re-merge succeeds, teardown"
git -C "$P" reset -q --hard main^
run bash "$ROOT/bin/fm-merge-local.sh" $ID >/dev/null 2>&1; echo "merge exit=$?"
echo "meta record: $(grep '^last_merge_attempt=' "$META" || echo '<none>')"
td $ID >/dev/null 2>"$LAB/td.err"; rc=$?; echo "teardown exit=$rc"; [ $rc -eq 0 ] || cat "$LAB/td.err"
echo "task meta still present: $([ -f "$META" ] && echo yes || echo no); work on main: $(git -C "$P" log --oneline main | grep -c 'finished fix')"
echo "=== [$LABEL] scenario C: same refused state as A, teardown --force"
rm -rf "$LAB"; mv "$LAB.snap" "$LAB"
td $ID --force >/dev/null 2>"$LAB/td.err"; rc=$?; echo "teardown --force exit=$rc"; [ $rc -eq 0 ] || tail -5 "$LAB/td.err"
echo "task meta still present: $([ -f "$META" ] && echo yes || echo no)"
