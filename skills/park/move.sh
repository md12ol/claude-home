#!/usr/bin/env bash
# Step 3 of /park: stamps the handoff, logs the issue, moves every file of $WORK_CURRENT to
# $WORK_PARKED/$SLUG/ and, in a docs repo, commits those paths alone as
# `Park <slug>: blocked on <BLOCKED>`, then, with MACHINES=multi, pushes that commit when the docs
# repo is on main.
#
#     SLUG='<slug>' BLOCKED_LONG='<the event that unblocks it>' BLOCKED='<short form>' bash move.sh
#
# Prints the `**Blocked on:**` line stamp.sh writes from BLOCKED_LONG; with TRACKER_CLI=none,
# `LOGGED: <issue file>` (the line `- <date>: Parked: blocked on <BLOCKED_LONG>`) or `NO ISSUE FILE:
# <reason>`; then `PARKED, committed` and `pushed` or `not pushed: <why>` (`MACHINES=single`, or
# planlib.sh's push_docs_main), or `PARKED, not a repo: nothing committed`. Every file moves, dotfiles included.
# Refuses, changing nothing, with one line and exit 1: `STOP: ...` where step 0 would stop;
# `BAD SLUG: '<slug>'; ...` for a slug load/unpark.sh would not accept (planlib.sh's slug_ok);
# `STOP: no /save commit since <time>; run Skill save first` when the docs tree has uncommitted
# changes and its HEAD is not a save commit (subject `Save:`, `Save <slug>:` or `save:`) from the
# last 30 minutes;
# `TAKEN: <dir> exists; free: <dir>-<n>` when the parked directory exists; `EMPTY: <current>` when
# there is nothing to move. The issue line is logged after the move, once.
set -uo pipefail
usage="usage: SLUG=<slug> BLOCKED_LONG=\"<event>\" BLOCKED=\"<short form>\" bash move.sh"
[[ -n "${SLUG:-}" && -n "${BLOCKED_LONG:-}" && -n "${BLOCKED:-}" ]] || { echo "$usage" >&2; exit 2; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
[[ -n "${WORK_CURRENT:-}" && -n "${WORK_PARKED:-}" ]] || { echo "STOP: no task directory here; run step 0 and do what it says"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$here/../save/planlib.sh"
slug_ok "$SLUG" || { echo "BAD SLUG: '$SLUG'; a slug is letters, digits, dots, underscores and dashes, opening with a letter or digit, or /load cannot unpark it; nothing moved"; exit 1; }
dest="$WORK_PARKED/$SLUG"
if [[ -e "$CLAUDE_DIR/$dest" ]]; then
    n=2; while [[ -e "$CLAUDE_DIR/$dest-$n" ]]; do n=$((n + 1)); done
    echo "TAKEN: $dest exists; free: $dest-$n; nothing moved"; exit 1
fi
shopt -s dotglob nullglob
files=("$CLAUDE_DIR/$WORK_CURRENT"/*)
[[ ${#files[@]} -gt 0 ]] || { echo "EMPTY: $WORK_CURRENT; nothing to park"; exit 1; }
repo=no; [[ -e "$CLAUDE_DIR/.git" ]] && repo=yes
if [[ $repo == yes ]]; then
    # The save must come first, and the git log is the one record of it a script can read. A save
    # with nothing new to write commits nothing, so a clean docs tree passes too.
    now="$(date +%s)"; since=$((now - 1800))
    head="$(git -C "$CLAUDE_DIR" log -1 --format='%ct %s' 2>/dev/null)"
    if [[ -n "$(git -C "$CLAUDE_DIR" status --porcelain 2>/dev/null)" ]] &&
       [[ ! "${head#* }" =~ ^([Ss]ave:|Save\ [^:]+:) || "${head%% *}" -lt $since ]]; then
        echo "STOP: no /save commit since $(date -d "@$since" '+%Y-%m-%d %H:%M' 2>/dev/null || date -r "$since" '+%Y-%m-%d %H:%M'); run Skill save first"
        exit 1
    fi
fi

# From the session's directory: stamp.sh resolves again, and inside .claude/ a per-repo project
# names no repo, so no task directory.
SLUG="$SLUG" BLOCKED="$BLOCKED_LONG" bash "$here/stamp.sh" || exit 1
cd "$CLAUDE_DIR" || exit 1
paths=("$WORK_CURRENT" "$dest")
if ! { mkdir -p "$dest" && mv "${files[@]}" "$dest"/; }; then
    echo "MOVE FAILED: $WORK_CURRENT to $dest; the stamp is written, no issue logged, check both"; exit 1
fi
# After the move, so a failed one logs nothing; a line already there (a rerun the same day) is not
# written again.
if [[ "$TRACKER_CLI" == none ]]; then
    issue="$(plan_issue_file "$CLAUDE_DIR" "$dest/plan.md")"
    if [[ -n "$issue" ]]; then
        line="- $(date +%Y-%m-%d): Parked: blocked on ${BLOCKED_LONG%.}"
        [[ "$(tr -d '\r' <"$issue" | grep -cxF -- "$line")" != 0 ]] || issue_log "$issue" "$line"
        echo "LOGGED: $issue"; paths+=("$issue")
    else echo "NO ISSUE FILE: the plan heading names no #<n> with a work/issues/<n>-*.md"; fi
fi
[[ $repo == yes ]] || { echo "PARKED, not a repo: nothing committed"; exit 0; }
# One add per path: git stages nothing when any pathspec of a call matches no file. A path with
# nothing tracked or staged under it would fail the commit's pathspec, so it is left out.
commit=()
for p in "${paths[@]}"; do
    git add -A -- "$p" 2>/dev/null
    [[ -n "$(git diff --cached --name-only -- "$p")" ]] && commit+=("$p")
done
# With no pathspec git would commit whatever else is staged in the docs repo under this subject.
((${#commit[@]})) || { echo "PARKED, not committed: nothing under the moved paths to commit"; exit 1; }
if out="$(git commit -q -m "Park $SLUG: blocked on $BLOCKED" -- "${commit[@]}" 2>&1)"; then echo "PARKED, committed"
    if [[ "${MACHINES:-single}" == multi ]] || ! git remote get-url --push origin >/dev/null 2>&1; then push_docs_main .
    else echo "not pushed: MACHINES=single"; fi
else echo "PARKED, not committed: $(tail -n1 <<<"$out")"; exit 1; fi
