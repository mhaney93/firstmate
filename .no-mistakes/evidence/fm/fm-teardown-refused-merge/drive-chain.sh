#!/usr/bin/env bash
# Live drive: real bin/fm-merge-local.sh refused with its status hidden by a pipe,
# then real bin/fm-teardown.sh on the same task, in a disposable marked lab home.
# Usage: drive-chain.sh <bin-dir> <scenario: refused|remerged|force>
set -u
BIN=$1; SCEN=$2
W=$(mktemp -d "${TMPDIR:-/tmp}/fm-live.XXXXXX")
LAB="$W/lab"
"$PWD/bin/fm-lab-home.sh" create "$LAB" >/dev/null
export FM_HOME="$LAB"
FAKE="$W/fakebin"; mkdir -p "$FAKE"
for t in treehouse tmux; do printf '#!/bin/sh\nexit 0\n' > "$FAKE/$t"; done
printf '#!/bin/sh\ncase "$1 $2" in "pr list") printf "count: 0 (showing first 0)\\npull_requests[]: []\\n";; "pr view") exit 1;; esac\nexit 0\n' > "$FAKE/gh-axi"
printf '#!/bin/sh\ncase "$1 $2" in "pr view") exit 1;; esac\nexit 0\n' > "$FAKE/gh"
printf '#!/bin/sh\nexit 0\n' > "$FAKE/no-mistakes"
chmod +x "$FAKE"/*
export PATH="$FAKE:$PATH"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
PROJ="$LAB/projects/proj"; WT="$W/wt"
git init -q -b main "$PROJ"; git -C "$PROJ" commit -q --allow-empty -m init
git -C "$PROJ" worktree add -q -b fm/task-x1 "$WT"
printf 'fix\n' > "$WT/fix.txt"; git -C "$WT" add fix.txt; git -C "$WT" commit -q -m 'finished fix'
git init -q --bare "$W/fork.git"; git -C "$PROJ" remote add fork "$W/fork.git"
git -C "$WT" push -q fork fm/task-x1; git -C "$PROJ" fetch -q fork
META="$LAB/state/task-x1.meta"
printf 'window=firstmate:fm-task-x1\nendpoint_task_id=task-x1\nkind=ship\nmode=local-only\nbranch=fm/task-x1\nproject=%s\nworktree=%s\nspawn_gen=live-1\n' "$PROJ" "$WT" > "$META"
( . "$PWD/bin/fm-dod-lib.sh"; fm_dod_accept_ship_done ship local-only "$WT" "$PROJ" \
  'done [at=1790000000]: ready in branch fm/task-x1' "$LAB/state" task-x1 "$META" ) >/dev/null 2>&1 \
  || echo "!! done acceptance failed"
# Diverge main so the local landing is refused.
git -C "$PROJ" commit -q --allow-empty -m 'diverged main'
echo "### \$ $BIN/fm-merge-local.sh task-x1 2>&1 | tail -n 1 ; echo pipeline-status=\$?"
"$BIN/fm-merge-local.sh" task-x1 2>&1 | tail -n 1; echo "pipeline-status=$?"
echo "### meta last_merge_attempt:"; grep '^last_merge_attempt=' "$META" || echo '(none recorded)'
if [ "$SCEN" = remerged ]; then
  git -C "$PROJ" reset -q --hard HEAD^
  echo "### re-run merge after restoring main"
  "$BIN/fm-merge-local.sh" task-x1 >/dev/null 2>&1; echo "merge exit=$?"
  echo "### meta last_merge_attempt:"; grep '^last_merge_attempt=' "$META"
fi
ARGS=(task-x1); [ "$SCEN" = force ] && ARGS+=(--force)
echo "### \$ $BIN/fm-teardown.sh ${ARGS[*]}"
"$BIN/fm-teardown.sh" "${ARGS[@]}" 2>&1 | tail -n 6; rc=${PIPESTATUS[0]}
echo "teardown exit=$rc"
echo "task meta present after teardown: $([ -f "$META" ] && echo yes || echo no)"
echo "fix commit on local main: $(git -C "$PROJ" merge-base --is-ancestor fm/task-x1 main && echo yes || echo no)"
rm -rf "$W"
