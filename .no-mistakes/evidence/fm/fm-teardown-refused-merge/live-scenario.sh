#!/usr/bin/env bash
# Live: real bin/fm-merge-local.sh refusal piped into real bin/fm-teardown.sh in a disposable lab home.
set -u
ROOT=$1; MODE=${2:-local-only}
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")
"$ROOT/bin/fm-lab-home.sh" create "$LAB" >/dev/null
trap 'rm -rf "$LAB"' EXIT
export GIT_AUTHOR_NAME=lab GIT_AUTHOR_EMAIL=lab@example.invalid GIT_COMMITTER_NAME=lab GIT_COMMITTER_EMAIL=lab@example.invalid
FB="$LAB/fakebin"; mkdir -p "$FB" "$LAB/bin"
# external services only (worktree pool, tmux windows, forge, gate) are stubbed
for t in treehouse tmux gh no-mistakes; do printf '#!/bin/sh\nexit 0\n' > "$FB/$t"; chmod +x "$FB/$t"; done
printf '#!/bin/sh\ncase "$1 $2" in "pr list") printf "count: 0 (showing first 0)\\npull_requests[]: []\\n";; esac\nexit 0\n' > "$FB/gh-axi"; chmod +x "$FB/gh-axi"
printf '#!/bin/sh\nexit 0\n' > "$LAB/bin/fm-guard.sh"; chmod +x "$LAB/bin/fm-guard.sh"
PROJ="$LAB/projects/demo"; WT="$LAB/wt"; META="$LAB/state/task-x1.meta"
git init -q -b main "$PROJ"; git -C "$PROJ" commit -q --allow-empty -m base
git -C "$PROJ" worktree add -q -b fm/task-x1 "$WT"
echo fix > "$WT/fix.txt"; git -C "$WT" add fix.txt; git -C "$WT" commit -q -m "finished fix"
X=$(git -C "$WT" rev-parse HEAD)
# the branch is also on a fork remote - the case that used to slip through
git init -q --bare "$LAB/fork.git"; git -C "$PROJ" remote add fork "$LAB/fork.git"
git -C "$WT" push -q fork fm/task-x1; git -C "$PROJ" fetch -q fork
printf 'window=firstmate:fm-task-x1\nendpoint_task_id=task-x1\nkind=ship\nmode=local-only\nbranch=fm/task-x1\nproject=%s\nworktree=%s\nspawn_gen=lab-1\n' "$PROJ" "$WT" > "$META"
run() { env -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE -u FM_PROJECTS_OVERRIDE \
  FM_HOME="$LAB" PATH="$FB:$PATH" "$@"; }
. "$ROOT/bin/fm-dod-lib.sh"
FM_HOME="$LAB" fm_dod_accept_ship_done ship local-only "$WT" "$PROJ" 'done [at=1790000000]: ready in branch fm/task-x1' "$LAB/state" task-x1 "$META" >/dev/null 2>&1 || echo "WARN done not accepted"
echo "== S1: main diverged; merge refused, piped through tail so its status is hidden, then teardown chained"
git -C "$PROJ" commit -q --allow-empty -m "main moved"
echo '$ fm-merge-local.sh task-x1 2>&1 | tail -n1 ; fm-teardown.sh task-x1'
run bash "$ROOT/bin/fm-merge-local.sh" task-x1 2>&1 | tail -n1; echo "(pipeline status: ${PIPESTATUS[1]})"
echo "meta record: $(grep '^last_merge_attempt=' "$META")"
run bash "$ROOT/bin/fm-teardown.sh" task-x1; echo "teardown rc=$?"
echo "task record still present: $([ -f "$META" ] && echo yes || echo no); worktree present: $([ -d "$WT" ] && echo yes || echo no)"
if [ "$MODE" = force ]; then
  echo; echo "== S3: captain OK'd discard: fm-teardown.sh task-x1 --force"
  run bash "$ROOT/bin/fm-teardown.sh" task-x1 --force >/dev/null 2>"$LAB/err"; echo "teardown --force rc=$?"; tail -3 "$LAB/err"
  echo "task record still present: $([ -f "$META" ] && echo yes || echo no)"
  exit 0
fi
echo; echo "== S2: default restored, merge re-run and lands; teardown now allowed"
git -C "$PROJ" reset -q --hard HEAD^
run bash "$ROOT/bin/fm-merge-local.sh" task-x1 2>&1 | tail -n2; echo "meta record: $(grep '^last_merge_attempt=' "$META")"
echo "main contains X: $(git -C "$PROJ" merge-base --is-ancestor "$X" main && echo yes || echo no)"
run bash "$ROOT/bin/fm-teardown.sh" task-x1 >"$LAB/out" 2>"$LAB/err"; echo "teardown rc=$?"; tail -3 "$LAB/out" "$LAB/err"
echo "task record still present: $([ -f "$META" ] && echo yes || echo no)"
