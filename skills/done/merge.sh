#!/usr/bin/env bash
# Step 5 of /done with MERGE=local: merges the task branch into main in the code checkout.
#
#     B="<branch>" MAIN="<main>" bash merge.sh
#
# With no local <branch> it prints `SKIPPED: no branch <branch> here; nothing to merge` and changes
# nothing. When the checkout, or the linked worktree that has <branch> checked out, has uncommitted
# tracked changes it prints `STOP: uncommitted code`, the changed files (`git status --short`, under
# `-- <worktree>` for the worktree's) and the line saying what the session does, and changes nothing.
# Otherwise it switches to <main> and runs `git merge --no-ff --no-edit <branch>`, then, when the
# merge succeeds and <main> holds <branch>, deletes it, even when its upstream lags, printing git's
# own output (`Deleted branch ...`); a branch a linked worktree (not the checkout itself) has
# checked out cannot be deleted, so it prints `KEPT: branch <branch> is checked out in <worktree>`
# instead and leaves both. A conflict is left for the caller to resolve
# and commit; a rerun then finds the branch merged (`Already up to date.`) and deletes it. Never
# pushes.
set -uo pipefail
[[ -n "${B:-}" && -n "${MAIN:-}" ]] || { echo "usage: B=\"<branch>\" MAIN=\"<main>\" bash merge.sh" >&2; exit 2; }
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
git -C "$PROJECT_DIR" rev-parse --verify --quiet "refs/heads/$B" >/dev/null ||
  { echo "SKIPPED: no branch $B here; nothing to merge"; exit 0; }
wt="$(plan_worktree "$PROJECT_DIR" "$B")"
# The checkout itself holding <branch> is not a linked worktree: the switch below frees it.
[[ -z "$wt" || "$(cd "$wt" && pwd -P)" != "$(cd "$PROJECT_DIR" && pwd -P)" ]] || wt=""
dirty="$(git -C "$PROJECT_DIR" status --short --untracked-files=no)"
wdirty=""; [[ -z "$wt" ]] || wdirty="$(git -C "$wt" status --short --untracked-files=no)"
if [[ -n "$dirty$wdirty" ]]; then
  echo "STOP: uncommitted code"
  [[ -z "$dirty" ]] || printf '%s\n' "$dirty"
  [[ -z "$wdirty" ]] || printf -- '-- %s\n%s\n' "$wt" "$wdirty"
  echo "Ask whether to commit it to $B, stash it, or stop, and end the turn there: archive nothing, commit nothing, never stash or reset it yourself."
  exit 0
fi
git -C "$PROJECT_DIR" switch "$MAIN" && git -C "$PROJECT_DIR" merge --no-ff --no-edit "$B" || exit 1
if [[ -n "$wt" ]]; then echo "KEPT: branch $B is checked out in $wt"
# -d would also refuse a branch merged here whose upstream lags; <main> holding it is the test.
elif git -C "$PROJECT_DIR" merge-base --is-ancestor "$B" "$MAIN"; then git -C "$PROJECT_DIR" branch -D "$B"
else echo "NOT DELETED: $B is not in $MAIN after the merge"; exit 1; fi
