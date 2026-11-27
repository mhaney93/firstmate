#!/usr/bin/env bash
# Live drive: real bin/fm-merge-local.sh refusal piped/chained into real bin/fm-teardown.sh
# in a disposable marked lab home. Only treehouse/tmux (worktree-return and window kill) are stubbed.
set -u
SRC=${1:?firstmate checkout}   # which bin/ to run
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX"); rmdir "$LAB"
"$SRC/bin/fm-lab-home.sh" create "$LAB" >/dev/null 2>&1 || bash "$PWD/bin/fm-lab-home.sh" create "$LAB" >/dev/null
trap 'rm -rf "$LAB"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$LAB/fakebin"; printf '#!/bin/sh\nexit 0\n' > "$LAB/fakebin/treehouse"; cp "$LAB/fakebin/treehouse" "$LAB/fakebin/tmux"; chmod +x "$LAB/fakebin/"*
case_setup() {  # <id>
  ID=$1; C="$LAB/projects/$ID"; P="$C/project"; WT="$C/wt"; META="$LAB/state/$ID.meta"
  git init -q -b main "$P"; git -C "$P" commit -q --allow-empty -m init
  git -C "$P" worktree add -q -b "fm/$ID" "$WT"
  echo work > "$WT/f.txt"; git -C "$WT" add f.txt; git -C "$WT" commit -q -m "finished fix"
  git init -q --bare "$C/fork.git"; git -C "$P" remote add fork "$C/fork.git"
  git -C "$WT" push -q fork "fm/$ID"; git -C "$P" fetch -q fork
  printf 'window=firstmate:fm-%s\nendpoint_task_id=%s\nkind=ship\nmode=local-only\nbranch=fm/%s\nproject=%s\nworktree=%s\nspawn_gen=lab-%s\n' \
    "$ID" "$ID" "$ID" "$P" "$WT" "$ID" > "$META"
  ( . "$SRC/bin/fm-dod-lib.sh"; FM_HOME="$LAB" fm_dod_accept_ship_done ship local-only "$WT" "$P" \
    "done [at=1790000000]: ready in branch fm/$ID" "$LAB/state" "$ID" "$META" ) >/dev/null 2>&1 || echo "(done record not accepted)"
}
run() { echo "\$ $*"; env -u NO_MISTAKES_GATE -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE \
  FM_HOME="$LAB" PATH="$LAB/fakebin:$PATH" bash -c "$*"; echo "[exit=$?]"; }
echo "=== Scenario A: refused local merge hidden by a pipe, then chained teardown ==="
case_setup task-a
git -C "$P" commit -q --allow-empty -m "main moved (diverged)"
run "'$SRC/bin/fm-merge-local.sh' task-a 2>&1 | tail -n1; '$SRC/bin/fm-teardown.sh' task-a"
echo "meta after: $(grep -c . "$META" 2>/dev/null && grep '^last_merge_attempt=' "$META" || echo 'TASK RECORD GONE (closed as landed)')"
echo "worktree exists after: $([ -d "$WT" ] && echo yes || echo no)"
echo "work on local main: $(git -C "$P" merge-base --is-ancestor "fm/task-a" main 2>/dev/null && echo yes || echo no)"
echo
echo "=== Scenario B: restore main, re-merge succeeds, teardown proceeds ==="
git -C "$P" reset -q --hard HEAD^
run "'$SRC/bin/fm-merge-local.sh' task-a; grep '^last_merge_attempt=' '$META'; '$SRC/bin/fm-teardown.sh' task-a"
echo "task record after: $([ -e "$META" ] && echo present || echo removed)"
echo
echo "=== Scenario C: refused merge, then --force discard ==="
case_setup task-c
git -C "$P" commit -q --allow-empty -m "main moved (diverged)"
run "'$SRC/bin/fm-merge-local.sh' task-c >/dev/null 2>&1; grep '^last_merge_attempt=' '$META'; '$SRC/bin/fm-teardown.sh' task-c --force"
echo "task record after: $([ -e "$META" ] && echo present || echo removed)"
echo
echo "=== Scenario D: no merge ever attempted (no record), branch only on fork ==="
case_setup task-d
run "'$SRC/bin/fm-teardown.sh' task-d"
echo "task record after: $([ -e "$META" ] && echo present || echo removed)"
