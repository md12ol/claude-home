#!/usr/bin/env bash
# Step 4 of /done: the gate's three opening lines, ready to copy, and the scanned part of its list.
#
#     CHECK='<the /check summary line>' REVIEW='<the number of code-review findings>' bash gate-scan.sh
#
# First `== gate lines ...` and under it `save: <id>` (the docs repo's HEAD when it is a save commit,
# `save: not a repo (...)` when the docs are no git repo, `save: code repo (...)` when the code repo
# tracks .claude/ and does not ignore its work/, else `save: none (<why>)`), `/check: run (<n> pass, <n> fail, <n> skip, <n> hits)` from CHECK
# (`== summary: ` and the `; logs in` tail dropped) or `/check: not run` when CHECK is empty, and
# `code-review: run (<n> findings)` or `code-review: not run` when REVIEW is empty; then `== gate
# list` with those two lines again as the list's items `1.` and `2.`. Then, each under
# a `== ` header: the plan's `[ ]` and `[~]` items with line numbers; the bullets under the plan's
# `## Open questions`, with line numbers, where the plan exists; the `TEMPORARY (` markers in
# the code checkout (git grep); when a linked worktree holds the plan's branch, `== plan branch
# worktree: <worktree> (<branch>)` with its `git status --short` and `== TEMPORARY markers
# (<worktree>, <branch>)`, or, when no checkout holds that branch, `== TEMPORARY markers (branch
# <branch>)` from the branch's tree; the work/issues.md entries whose `Filed:` (bold or
# not, `- **Filed:**` too) is still `not yet`, the `### <` template skipped, with their count in the header;
# with TRACKER_FIRST=no the `### ` headings of work/hotfixes.md and work/deferred.md where they
# exist; with TRACKER_CLI=none the work/issues/*.md files not `Status: closed`; whether
# work/collab.md exists. `(none)` or `(clean)` under a header means the scan found nothing there.
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
W="$CLAUDE_DIR/work"
plan="$CLAUDE_DIR/$WORK_CURRENT/plan.md"

# Printed ready-made, so the model copies them as they are instead of formatting them.
echo "== gate lines: copy these three as plain text, never in a code fence, then one numbered list"
if [[ ! -e "$CLAUDE_DIR/.git" ]]; then
  # The string parent, not $CLAUDE_DIR/.., which a .claude junction resolves into another repo.
  code="${CLAUDE_DIR%/*}"
  if git -C "$code" ls-files --error-unmatch -- .claude >/dev/null 2>&1 && ! git -C "$code" check-ignore -q .claude/work; then
    echo "save: code repo ($(tool_path "$CLAUDE_DIR") is tracked by the code repo, so a save commits nothing; the docs are committed with the code)"
  else echo "save: not a repo ($(tool_path "$CLAUDE_DIR") is not a git repo, so a save commits nothing)"; fi
else
  head="$(git -C "$CLAUDE_DIR" log -1 --format='%h %s' 2>/dev/null)"
  if [[ "${head#* }" =~ ^([Ss]ave:|Save\ [^:]+:) ]]; then echo "save: ${head%% *}"
  else echo "save: none (the docs HEAD ${head:-(no commit)} is no save commit; run step 2)"; fi
fi
c="${CHECK:-}"; c="${c#== summary: }"; c="${c%%;*}"; c="${c%% - logs in*}"; reu=""
if [[ "$c" == *" - reused from "* ]]; then reu=", reused from ${c##* - reused from }"; c="${c%% - reused from *}"; fi
if [[ -n "$c" ]]; then cl="/check: run ($c)$reu"; else cl="/check: not run"; fi
r="${REVIEW:-}"; r="${r%% *}"
if [[ -n "$r" ]]; then rl="code-review: run ($r findings)"; else rl="code-review: not run"; fi
echo "$cl"; echo "$rl"
echo "== gate list: its items 1 and 2, copied as printed; failures and findings hang under them"
echo "1. $cl"; echo "2. $rl"

echo "== plan: open items ($WORK_CURRENT/plan.md)"
if [[ -f "$plan" ]]; then tr -d '\r' < "$plan" | grep -nE '^[[:space:]]*([-*]|[0-9]+\.) \[( |~)\]' || echo "(none)"
else echo "(no plan.md)"; fi
if [[ -f "$plan" ]]; then
  echo "== plan: open questions ($WORK_CURRENT/plan.md)"
  q="$(tr -d '\r' < "$plan" | awk '/^## / { in_q = ($0 ~ /^## Open questions/); next }
      in_q && /^[[:space:]]*([-*]|[0-9]+\.) / { print NR ":" $0 }')"
  printf '%s\n' "${q:-(none)}"
fi

echo "== TEMPORARY markers ($(tool_path "$PROJECT_DIR"))"
git -C "$PROJECT_DIR" grep -n "TEMPORARY (" -- . 2>/dev/null || echo "(none)"
# A task worked in a linked worktree has its changes and markers there, not in PROJECT_DIR.
b="$(plan_branch "$plan")"
wt="$(plan_worktree "$PROJECT_DIR" "$b")"
if [[ -n "$wt" && ! "$wt" -ef "$PROJECT_DIR" ]]; then
  echo "== plan branch worktree: $(tool_path "$wt") ($b)"
  s="$(git -C "$wt" status --short 2>/dev/null)"; printf '%s\n' "${s:-(clean)}"
  echo "== TEMPORARY markers ($(tool_path "$wt"), $b)"
  git -C "$wt" grep -n "TEMPORARY (" -- . 2>/dev/null || echo "(none)"
elif [[ -z "$wt" && -n "$b" ]] && git -C "$PROJECT_DIR" rev-parse --verify --quiet "refs/heads/$b" >/dev/null; then
  echo "== TEMPORARY markers (branch $b)"
  git -C "$PROJECT_DIR" grep -n "TEMPORARY (" "$b" -- . 2>/dev/null || echo "(none)"
fi

if [[ -f "$W/issues.md" ]]; then
  # The entry whose heading opens `### <` is the file's template; its `Filed: not yet` is no finding,
  # and neither is one in the intro above the first heading.
  list="$(tr -d '\r' < "$W/issues.md" | awk '
      /^### / { h = $0; n = NR; t = (substr($0, 1, 5) == "### <"); seen = 0 }
      h != "" && !t && !seen && /Filed(\*\*)?:(\*\*)? *(\*\*)?not yet/ { print n ": " h; seen = 1 }')"
  n=0; [[ -n "$list" ]] && n="$(printf '%s\n' "$list" | wc -l | tr -d ' ')"
  echo "== work/issues.md: $n not yet filed"
  [[ -n "$list" ]] && printf '%s\n' "$list"
else
  echo "== work/issues.md: no file"
fi

if [[ "$TRACKER_FIRST" == no ]]; then
  for f in hotfixes.md deferred.md; do
    [[ -f "$W/$f" ]] || continue
    echo "== work/$f: entries"
    tr -d '\r' < "$W/$f" | grep -n '^### [^<]' || echo "(none)"
  done
fi

if [[ "$TRACKER_CLI" == none && -d "$W/issues" ]]; then
  echo "== work/issues/: open files"
  found=0
  for f in "$W/issues"/*.md; do
    [[ -f "$f" ]] || continue
    grep -qE '^Status: *closed' "$f" && continue
    echo "${f#"$CLAUDE_DIR/"}"; found=1
  done
  [[ $found -eq 1 ]] || echo "(none)"
fi

if [[ -f "$W/collab.md" ]]; then echo "== work/collab.md: exists ($(grep -c '^#' "$W/collab.md" | tr -d ' ') headings); read it for items this task settled"
else echo "== work/collab.md: no file"; fi
exit 0
