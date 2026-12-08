#!/usr/bin/env bash
# Step 8 of /done: stages the working docs and commits them to the docs repo. Never pushes.
#
#     SLUG="<slug>" bash commit.sh        # commits as "Done: <slug>"
#
# With PEOPLE=shared only work/archive, work/*.md, work/<owner>/ and work/issues are staged, so
# another owner's directory never enters the commit, and a user.email not in work/owners.txt stages
# nothing: `STOP: ...`, exit 1; otherwise everything under $CLAUDE_DIR. Prints
# the staged list (git status --short), an `EOL ONLY: <file>` or `EOL CHANGED: <file> (...)` line
# for each staged file whose line endings changed, then `done: <commit id>`. Otherwise it prints
# `NOT A REPO: <dir>; nothing committed`, `CODE REPO: <dir> is tracked by the code repo ...; nothing
# committed by /done` (a .claude/ with no .git that the code repo tracks and whose work/ it does not
# ignore), `done: nothing to commit` (the add staged nothing) or `done: not committed (<git's last
# line>)`.
set -uo pipefail
[[ -n "${SLUG:-}" ]] || { echo "usage: SLUG=\"<slug>\" bash commit.sh" >&2; exit 2; }
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
# With no owner, work/$OWNER_DIR is work/ itself: every owner's directory would be staged.
[[ "$PEOPLE" != shared || -n "${OWNER_DIR:-}" ]] || { echo "STOP: git user.email '${GIT_EMAIL:-}' is not in work/owners.txt; nothing committed"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
if [[ ! -e "$CLAUDE_DIR/.git" ]]; then
  if docs_in_code_repo "$CLAUDE_DIR"; then
    echo "CODE REPO: $CLAUDE_DIR is tracked by the code repo and is committed with the code; nothing committed by /done"
  else echo "NOT A REPO: $CLAUDE_DIR; nothing committed"; fi
  exit 0
fi
# A shared commit names the pathspecs with something staged: with none, git would take whatever else
# is staged, another owner's directory included. A merge being concluded is committed whole, since
# git refuses a pathspec then.
only=() whole=""
[[ "$PEOPLE" == shared ]] && ! git -C "$CLAUDE_DIR" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || whole=1
if [[ "$PEOPLE" == shared ]]; then
  set -- work/archive ':(glob)work/*.md'; [[ -e "$CLAUDE_DIR/work/$OWNER_DIR" ]] && set -- "$@" "work/$OWNER_DIR"
  [[ -d "$CLAUDE_DIR/work/issues" ]] && set -- "$@" work/issues
  # One add per pathspec: git stages nothing at all when any pathspec of a call matches no file.
  for p in "$@"; do
    git -C "$CLAUDE_DIR" add -A -- "$p" 2>/dev/null
    [[ -n "$whole" || -z "$(git -C "$CLAUDE_DIR" diff --cached --name-only -- "$p")" ]] || only+=("$p")
  done
else git -C "$CLAUDE_DIR" add -A; fi
git -C "$CLAUDE_DIR" status --short
if [[ -z "$whole" && ${#only[@]} -eq 0 ]] || git -C "$CLAUDE_DIR" diff --cached --quiet; then echo "done: nothing to commit"; exit 0; fi
eol_report "$CLAUDE_DIR"
if out="$(git -C "$CLAUDE_DIR" commit -q -m "Done: $SLUG" -- ${only[@]+"${only[@]}"} 2>&1)"; then
  echo "done: $(git -C "$CLAUDE_DIR" rev-parse --short HEAD)"
else
  echo "done: not committed ($(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1))"
fi
exit 0
