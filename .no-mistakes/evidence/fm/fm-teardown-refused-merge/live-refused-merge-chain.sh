#!/usr/bin/env bash
# Live drive of issue #8782: a refused bin/fm-merge-local.sh whose exit status is
# hidden by a pipe, chained into bin/fm-teardown.sh, in a disposable marked lab
# FM_HOME. Runs the same chain against the base commit's bin/ and the change's bin/.
# Usage: live-refused-merge-chain.sh <worktree-root> <base-commit>
set -u
WTROOT=$1 BASE_COMMIT=$2
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")
trap 'TMUX_TMPDIR="$LAB/tmux" tmux -L fm-lab kill-server 2>/dev/null; rm -rf "$LAB"' EXIT
"$WTROOT/bin/fm-lab-home.sh" create "$LAB" >/dev/null || exit 1
mkdir -p "$LAB/tmux" "$LAB/stubs" "$LAB/basebin"
git -C "$WTROOT" archive "$BASE_COMMIT" bin | tar -x -C "$LAB/basebin"
# External boundaries only: treehouse pool return, forge lookups, no-mistakes runs.
printf '#!/bin/sh\nexit 0\n' > "$LAB/stubs/treehouse"
printf '#!/bin/sh\ncase "$1 $2" in "pr list") echo "count: 0 (showing first 0)"; echo "pull_requests[]: []";; esac\nexit 0\n' > "$LAB/stubs/gh-axi"
printf '#!/bin/sh\nexit 0\n' > "$LAB/stubs/no-mistakes"
chmod +x "$LAB/stubs/"*
export GIT_AUTHOR_NAME=lab GIT_AUTHOR_EMAIL=lab@example.invalid GIT_COMMITTER_NAME=lab GIT_COMMITTER_EMAIL=lab@example.invalid

fmenv() {  # run with the lab home only, no inherited fleet overrides
  env -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE \
    -u FM_PROJECTS_OVERRIDE -u FM_GATE_REFUSE_BYPASS \
    FM_HOME="$LAB" TMUX_TMPDIR="$LAB/tmux" PATH="$LAB/stubs:$PATH" "$@"
}

make_task() {  # <id>
  local id=$1 proj="$LAB/projects/$1" wt="$LAB/wt-$1"
  git init -q -b main "$proj"
  git -C "$proj" commit -q --allow-empty -m base
  git -C "$proj" worktree add -q -b "fm/$id" "$wt"
  printf 'approved work\n' > "$wt/feature.txt"
  git -C "$wt" add feature.txt && git -C "$wt" commit -q -m "finished fix"
  git init -q --bare "$LAB/fork-$id.git"
  git -C "$proj" remote add fork "$LAB/fork-$id.git"
  git -C "$wt" push -q fork "fm/$id"
  git -C "$proj" fetch -q fork
  printf 'window=firstmate:fm-%s\nendpoint_task_id=%s\nkind=ship\nmode=local-only\nbranch=fm/%s\nproject=%s\nworktree=%s\nspawn_gen=lab-%s\n' \
    "$id" "$id" "$id" "$proj" "$wt" "$id" > "$LAB/state/$id.meta"
  ( . "$WTROOT/bin/fm-dod-lib.sh"
    FM_HOME="$LAB" fm_dod_accept_ship_done ship local-only "$wt" "$proj" \
      "done [at=1790000000]: ready in branch fm/$id" "$LAB/state" "$id" "$LAB/state/$id.meta" ) \
    || { echo "done head not accepted for $id"; exit 1; }
  # The default branch moves on, so the fast-forward landing will refuse.
  git -C "$proj" commit -q --allow-empty -m "main moved on"
}

chain() {  # <bin-dir> <id> [teardown args] - the issue's hidden-refusal chain
  local bin=$1 id=$2; shift 2
  echo "\$ fm-merge-local.sh $id 2>&1 | tail -n 1; fm-teardown.sh $id $*"
  ( cd "$WTROOT" && fmenv bash "$bin/fm-merge-local.sh" "$id" 2>&1 | tail -n 1 )
  echo "  (pipeline status hid the merge exit: ${PIPESTATUS[0]})"
  ( cd "$WTROOT" && fmenv bash "$bin/fm-teardown.sh" "$id" "$@" ) > "$LAB/td.out" 2>&1
  local rc=$?
  sed 's/^/  | /' "$LAB/td.out" | grep -Ei 'refused|landed|discard|force|torn|error' | head -8
  echo "  teardown exit=$rc"
}

report() {  # <id>
  local id=$1 proj="$LAB/projects/$1"
  echo "  meta present: $([ -e "$LAB/state/$id.meta" ] && echo yes || echo no)"
  [ -e "$LAB/state/$id.meta" ] && echo "  record: $(grep '^last_merge_attempt=' "$LAB/state/$id.meta" || echo none)"
  echo "  feature.txt on local main: $(git -C "$proj" cat-file -e main:feature.txt 2>/dev/null && echo yes || echo NO)"
}

echo "=== A. BASE ($BASE_COMMIT) bin/: refused merge hidden by pipe, then teardown ==="
make_task base-task
chain "$LAB/basebin/bin" base-task
report base-task

echo
echo "=== B. CHANGE bin/: same chain ==="
make_task fix-task
chain "$WTROOT/bin" fix-task
report fix-task

echo
echo "=== C. CHANGE: restore main, re-run the merge (lands), then teardown ==="
git -C "$LAB/projects/fix-task" reset -q --hard main^
chain "$WTROOT/bin" fix-task
report fix-task

echo
echo "=== D. CHANGE: refused merge, then teardown --force (explicit discard) ==="
make_task force-task
chain "$WTROOT/bin" force-task --force
report force-task
