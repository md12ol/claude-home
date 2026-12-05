#!/usr/bin/env bash
# Step 5 of /done with MERGE=pr: deletes the task branch only once main contains it.
#
#     B="<branch>" MAIN="<main>" bash delete-merged.sh
#
# Runs `git branch -d <branch>` (git prints `Deleted branch ...`) when `git branch --merged <main>`
# lists it; prints `KEPT: branch <branch> is checked out in <worktree>` when a linked worktree holds
# it, since git cannot delete it then; otherwise prints `NOT MERGED: <branch> waits on its PR; left
# alone (a squash or rebase merge also reads as unmerged here: check the PR's state)`. The last two
# touch nothing.
set -uo pipefail
[[ -n "${B:-}" && -n "${MAIN:-}" ]] || { echo "usage: B=\"<branch>\" MAIN=\"<main>\" bash delete-merged.sh" >&2; exit 2; }
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
# Captured, not piped into grep -q: under pipefail grep's early exit makes git's SIGPIPE a failure.
merged="$(git -C "$PROJECT_DIR" branch --merged "$MAIN")"
if ! grep -qx "[ *+] $B" <<<"$merged"; then echo "NOT MERGED: $B waits on its PR; left alone (a squash or rebase merge also reads as unmerged here: check the PR's state)"
elif wt="$(plan_worktree "$PROJECT_DIR" "$B")" && [[ -n "$wt" ]]; then echo "KEPT: branch $B is checked out in $wt"
else git -C "$PROJECT_DIR" branch -d "$B"; fi
