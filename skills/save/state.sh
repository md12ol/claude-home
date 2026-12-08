#!/usr/bin/env bash
# Step 0 of /save, and of a standalone /sweep: the resolve line, then the git state of every repo
# the save reports on and the docs the save reads.
#
#     bash state.sh [skill]      # skill: whose resolve line and local/<skill>.md (default save)
#
# Prints skills/resolve.sh's output for <skill> first, and stops there unless its first line is
# `docs=...` (a `LITE:` line and the handoff under it end the output too). Then, for the code checkout (with SUB_REPOS, each repo) and then the docs repo,
# `== <dir> (<branch>)` followed by `git status --short` and the last line of `git diff --stat`;
# when a linked worktree holds the plan's branch, `== <worktree> (<branch>) plan branch worktree of
# <repo>` and the same two after it. Then, each under a `== ` header: plan.md and handoff.md of
# $WORK_CURRENT (or `(none)`); the plan's issue (`== plan issue: #<n>`, `== plan issue: none in
# heading`); the plan's branch (`== plan branch: <branch>`, then `present in <dir>` or `absent from
# <dir>` per code repo, from `git branch --list`; `== plan branch: none in plan`); the first 30 lines
# of history.md; the last 40 lines of work/decisions.md and of work/traps.md; the headings of the
# staging files where TRACKER_FIRST=no, then `== work/issues.md entries the plan names`: for each
# entry whose title the plan quotes, `<line>: <title> [(<tier>)] -> remove it in this save: ...` when
# a merge commit on main holds the plan's branch, else `-> update it in this save: ...`, or
# `(none)`; the `TEMPORARY (` markers from git grep in each code repo
# (`-- <dir>`), in the plan branch's worktree (`-- <worktree> (<branch>)`) or, where no checkout
# holds that branch, in the branch itself (`-- <dir> branch <branch>`, lines `<branch>:<file>:...`);
# with MACHINES=multi, `== machine stamp` and the handoff's `**Machine:** <host> - saved <date> -
# <code HEAD>` line. In a Claude Code session it first leaves the stamp sweep/list.sh looks for.
set -uo pipefail
# Loops read pipes in this shell: under Git Bash a `< <(...)` can read another process's data.
shopt -s lastpipe
here="$(dirname "${BASH_SOURCE[0]}")"
# sweep/list.sh refuses a list in a session that never ran this script.
sid="${CLAUDE_CODE_SESSION_ID:-}"; sid="${sid//[^A-Za-z0-9-]/}"
[[ -z "$sid" ]] || { : > "${TMPDIR:-/tmp}/claude-step0-$sid"; } 2>/dev/null ||
    echo "STAMP NOT WRITTEN: ${TMPDIR:-/tmp}/claude-step0-$sid; sweep/list.sh will say STEP 0 NOT RUN: report this line then, never rerun step 0 for it"
# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
verdict="$(env_run "$here/../resolve.sh" "${1:-save}")"
printf '%s\n' "$verdict"
[[ "$verdict" == docs=* ]] || exit 0
# lib_path comes from env-lib.sh, which shellcheck does not follow here.
# shellcheck source=../../hooks/lib.sh disable=SC2154
. "$lib_path"
# shellcheck source=planlib.sh
. "$here/planlib.sh"
repos=("$PROJECT_DIR")
if [[ -n "$SUB_REPOS" ]]; then
  base="$(cd "$CLAUDE_DIR" && cd "$(pwd -P)/.." && pwd)"; repos=()
  for r in $SUB_REPOS; do repos+=("$base/$r"); done
fi
b=""; [[ -n "${WORK_CURRENT:-}" ]] && b="$(plan_branch "$CLAUDE_DIR/$WORK_CURRENT/plan.md")"
gitstate() { git -C "$1" status --short 2>/dev/null; git -C "$1" diff --stat 2>/dev/null | tail -1; }
# A task worked in a linked worktree (WORKTREES; /orchestrate where it exists) has its changes
# there, not in the main checkout that PROJECT_DIR names.
wts=()
for d in "${repos[@]}"; do
  echo "== $(tool_path "$d") ($(git -C "$d" branch --show-current 2>/dev/null || echo 'not a git repo'))"
  gitstate "$d"
  wt="$(plan_worktree "$d" "$b")"
  if [[ -n "$wt" && ! "$wt" -ef "$d" ]]; then
    echo "== $(tool_path "$wt") ($b) plan branch worktree of $(tool_path "$d")"; gitstate "$wt"; wts+=("$wt")
  fi
done
echo "== $(tool_path "$CLAUDE_DIR") ($(git -C "$CLAUDE_DIR" branch --show-current 2>/dev/null || echo 'not a git repo'))"
gitstate "$CLAUDE_DIR"
[[ -n "${WORK_CURRENT:-}" ]] || exit 0
cd "$CLAUDE_DIR" || exit 1
show() { echo "== $1"; if [[ -f "$2" ]]; then tr -d '\r' < "$2" | eval "${3:-cat}"; else echo "(none)"; fi; }
show "$WORK_CURRENT/plan.md" "$WORK_CURRENT/plan.md"
show "$WORK_CURRENT/handoff.md" "$WORK_CURRENT/handoff.md"
if [[ -f "$WORK_CURRENT/plan.md" ]]; then
  n="$(plan_issue "$WORK_CURRENT/plan.md")"
  if [[ -n "$n" ]]; then echo "== plan issue: #$n"; else echo "== plan issue: none in heading"; fi
fi
if [[ -z "$b" ]]; then echo "== plan branch: none in plan"
else
  echo "== plan branch: $b"
  for d in "${repos[@]}"; do
    if [[ -n "$(git -C "$d" branch --list "$b" 2>/dev/null)" ]]; then echo "present in $(tool_path "$d")"; else echo "absent from $(tool_path "$d")"; fi
  done
fi
# An entry whose title the plan quotes is the finding this task works on. Once a merge commit on
# main holds the plan's branch the entry is resolved, and the save removes it so that /done never
# inherits it as a gate question. Quotes, case and line wrapping are ignored in the match.
# Quotes of any kind become `|`, so a title counts only where the plan quotes it whole (or gives it
# a line of its own): a short title met in passing is not a naming.
norm() { tr -d '\r' | tr '\n\t' '  ' | tr "\"'\`" '|||' | tr 'A-Z' 'a-z' | tr -s ' '; }
named_entries() {
  local verdict="" d m sha n tier t tn plan_n hit=0
  for d in "${repos[@]}"; do
    [[ -n "$b" && -n "$(git -C "$d" branch --list "$b" 2>/dev/null)" ]] || continue
    m="$(repo_main "$d")"; sha="$(merged_by "$d" "$b")"
    if [[ -z "$sha" ]]; then verdict="update it in this save: $b is not merged into $m in $(tool_path "$d")"; break; fi
    verdict="remove it in this save: $b is merged into $m in $(tool_path "$d") (merge $sha)"
  done
  [[ -n "$verdict" ]] || verdict="update it in this save: ${b:-no branch in the plan}${b:+ is in no repo}"
  echo "== work/issues.md entries the plan names"
  plan_n="$(norm < "$WORK_CURRENT/plan.md")"
  plan_l="$(tr -d '\r' < "$WORK_CURRENT/plan.md" | sed -E 's/^[[:space:]]*(#+|[-*]( \[.\])?|[0-9]+\.)[[:space:]]+//' |
    while IFS= read -r l; do printf '%s' "$l" | norm; echo; done)"
  # A unit separator between the fields: an entry above the first `## ` heading has no tier, and a
  # read split on tabs would merge that empty field away.
  tr -d '\r' < work/issues.md | awk '/^## /{ s = substr($0, 4); sub(/:.*/, "", s) } /^### [^<]/{ print NR "\037" s "\037" substr($0, 5) }' |
    while IFS=$'\037' read -r n tier t; do
      tn="$(printf '%s' "$t" | norm)"; tn="${tn# }"; tn="${tn% }"
      [[ -n "$tn" ]] || continue
      if [[ "$plan_n" == *"|$tn|"* || $'\n'"$plan_l"$'\n' == *$'\n'"$tn"$'\n'* ]]; then
        echo "$n: $t${tier:+ ($tier)} -> $verdict"; hit=1
      fi
    done
  [[ $hit -eq 1 ]] || echo "(none)"
}
show "$WORK_CURRENT/history.md (first 30 lines)" "$WORK_CURRENT/history.md" "head -n 30"
show "work/decisions.md (last 40 lines)" "work/decisions.md" "tail -n 40"
show "work/traps.md (last 40 lines)" work/traps.md "tail -n 40"
if [[ "${TRACKER_CLI:-none}" == gh && "${TRACKER_FIRST:-yes}" == no ]]; then
  for f in work/issues.md work/hotfixes.md work/deferred.md; do
    [[ -f "$f" ]] && { echo "== $f headings"; grep -n '^### [^<]' "$f" | tr -d '\r'; }
  done
  [[ -f work/issues.md && -f "$WORK_CURRENT/plan.md" ]] && named_entries
fi
echo "== TEMPORARY markers"
found=0
marks() { local out; out="$(git -C "$1" grep -n 'TEMPORARY (' "${@:3}" -- . 2>/dev/null)" && [[ -n "$out" ]] && { echo "-- $2"; echo "$out"; found=1; }; }
for d in "${repos[@]}"; do
  marks "$d" "$(tool_path "$d")"
  # A plan branch no checkout holds is grepped as a tree: its markers are the gate's too.
  if [[ -n "$b" && -n "$(git -C "$d" branch --list "$b" 2>/dev/null)" && "$(git -C "$d" branch --show-current 2>/dev/null)" != "$b" && -z "$(plan_worktree "$d" "$b")" ]]; then
    marks "$d" "$(tool_path "$d") branch $b" "$b"
  fi
done
for wt in "${wts[@]}"; do marks "$wt" "$(tool_path "$wt") ($b)"; done
[[ $found -eq 1 ]] || echo "(none)"
if is_multi_machine; then echo "== machine stamp"; machine_stamp; fi
exit 0
