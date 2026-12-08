#!/usr/bin/env bash
# Step 8 of /save: stages the working docs and commits them to the docs repo. Never pushes.
#
#     MSG="<one line>" bash commit.sh        # commits as "Save: <one line>"
#
# With PEOPLE=shared only work/<owner>/ and work/*.md are staged, so another owner's directory never
# enters the commit, and a user.email not in work/owners.txt stages nothing: `STOP: ...`, exit 1;
# otherwise everything under $CLAUDE_DIR. Prints the staged list (git status
# --short), an `EOL ONLY: <file>` or `EOL CHANGED: <file> (...)` line for each staged file whose line
# endings changed, then `save: <commit id>`; or `NOT A REPO: <dir>; nothing committed`, `CODE
# REPO: <dir> is tracked by the code repo ...; nothing committed by /save` (a .claude/ with no .git
# that the code repo tracks and whose work/ it does not ignore, after the handoff checks below),
# `save: nothing to commit` (the add staged nothing) or `save: not committed (<git's last line>)`.
# A handoff that names `$WORK_...` or `$CLAUDE_DIR` stages nothing: a `VARIABLE: <file>:<line>:
# <text>` line per hit, then `save: not committed (<file> names a shell variable; ...)`. So does one
# holding `**Open questions:**` without `**Where things stand:**` and `**Start here:**`: `save: not
# committed (<file> holds open questions but no <missing lines>; ...)`. So does one whose Start
# here waits on an answer (start-here.sh's `GATED:` and `save: not committed` lines). A
# local/save.md line naming step 8 with "replace" or "instead": `STOP: ...`, exit 1. The `STOP`
# lines exit 1; every other line, a refusal included, exits 0: the printed lines are the contract.
set -uo pipefail
[[ -n "${MSG:-}" ]] || { echo "usage: MSG=\"<one line>\" bash commit.sh" >&2; exit 2; }
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
# With no owner, work/$OWNER_DIR is work/ itself: every owner's directory would be staged.
[[ "$PEOPLE" != shared || -n "${OWNER_DIR:-}" ]] || { echo "STOP: git user.email '${GIT_EMAIL:-}' is not in work/owners.txt; nothing committed"; exit 1; }
# shellcheck source=planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/planlib.sh"
in_code=""
if [[ ! -e "$CLAUDE_DIR/.git" ]]; then
  if docs_in_code_repo "$CLAUDE_DIR"; then
    in_code=1
  else echo "NOT A REPO: $CLAUDE_DIR; nothing committed"; exit 0; fi
fi
# An addendum that replaces this step stages less than this script does: running this one instead
# would commit another owner's entries in work/*.md.
if [[ -f "$CLAUDE_DIR/local/save.md" ]] && l="$(tr -d '\r' <"$CLAUDE_DIR/local/save.md" | grep -niE 'step 8' | grep -iE 'replac|instead' | head -1)" && [[ -n "$l" ]]; then
  echo "STOP: local/save.md:${l%%:*} replaces step 8; run its commands instead, nothing committed"
  exit 1
fi
# The next session reads the handoff as text, where $WORK_CURRENT expands to nothing.
h="${WORK_CURRENT:+$WORK_CURRENT/handoff.md}"
if [[ -n "$h" && -f "$CLAUDE_DIR/$h" ]] && vars="$(tr -d '\r' < "$CLAUDE_DIR/$h" | grep -nE '\$\{?[A-Z_][A-Z0-9_]*')"; then
  printf '%s\n' "$vars" | sed "s|^|VARIABLE: $h:|"
  echo "save: not committed ($h names a shell variable; write the path the resolve line printed, then run this again)"
  exit 0
fi
if [[ -n "$h" ]] && ! bash "$(dirname "${BASH_SOURCE[0]}")/start-here.sh" "$CLAUDE_DIR/$h" "$h"; then exit 0; fi
if [[ -n "$h" && -f "$CLAUDE_DIR/$h" ]] && grep -q '^\*\*Open questions:\*\*' "$CLAUDE_DIR/$h"; then
  lack=""
  for l in 'Where things stand' 'Start here'; do
    grep -q "^\*\*$l:\*\*" "$CLAUDE_DIR/$h" || lack+="${lack:+ and }**$l:**"
  done
  if [[ -n "$lack" ]]; then
    echo "save: not committed ($h holds open questions but no $lack; write them as step 7 says, then run this again)"
    exit 0
  fi
fi
if [[ -n "$in_code" ]]; then
  echo "CODE REPO: $CLAUDE_DIR is tracked by the code repo and is committed with the code; nothing committed by /save"
  exit 0
fi
# A shared commit names the pathspecs with something staged: with none, git would take whatever else
# is staged, another owner's directory included. A merge being concluded is committed whole, since
# git refuses a pathspec then.
only=() whole=""
[[ "$PEOPLE" == shared ]] && ! git -C "$CLAUDE_DIR" rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1 || whole=1
if [[ "$PEOPLE" == shared ]]; then
  set -- ':(glob)work/*.md'; [[ -e "$CLAUDE_DIR/work/$OWNER_DIR" ]] && set -- "work/$OWNER_DIR" "$@"
  # One add per pathspec: git stages nothing at all when any pathspec of a call matches no file.
  for p in "$@"; do
    git -C "$CLAUDE_DIR" add -A -- "$p" 2>/dev/null
    [[ -n "$whole" || -z "$(git -C "$CLAUDE_DIR" diff --cached --name-only -- "$p")" ]] || only+=("$p")
  done
else git -C "$CLAUDE_DIR" add -A; fi
git -C "$CLAUDE_DIR" status --short
if [[ -z "$whole" && ${#only[@]} -eq 0 ]] || git -C "$CLAUDE_DIR" diff --cached --quiet; then echo "save: nothing to commit"; exit 0; fi
eol_report "$CLAUDE_DIR"
if out="$(git -C "$CLAUDE_DIR" commit -q -m "Save: $MSG" -- ${only[@]+"${only[@]}"} 2>&1)"; then
  echo "save: $(git -C "$CLAUDE_DIR" rev-parse --short HEAD)"
else
  echo "save: not committed ($(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -1))"
fi
exit 0
