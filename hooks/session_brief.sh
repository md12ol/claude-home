#!/usr/bin/env bash
# SessionStart (via session_start.sh): prints where the current task stands. It does not replace
# `load`, which verifies the handoff against the repo. Reads files off disk; the only network call is
# the open-issue count per sub-repo at a SUB_REPOS project's root, and only when gh is installed.
#
#     cd <project or a dir inside it> && bash session_brief.sh
#
# Silent when the project has no .claude/work, but for lib.sh's lite_brief line below a family root. Always exits 0: a hook that fails takes the session
# start with it.

set -uo pipefail
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

claude_resolve "$PWD" || exit 0
skip_if_project_hook "session_brief.sh" "$PWD"
load_conf
W="$CLAUDE_DIR/work"

# A docs clone with work/ missing is a partial clone; say how to fix it. Without a DOCS_REPO_URL there
# is nothing to clone, and a missing work/ just means a project with no working docs: stay silent.
if [[ ! -d "$W" ]]; then
    if is_managed && [[ -n "$DOCS_REPO_URL" ]]; then
        echo "--- .claude/work ---"
        echo "STOP: .claude/ is incomplete: work/ is missing. It is a clone of $DOCS_REPO_NAME:"
        echo "    $(clone_hint)"
        echo "Until then no working docs are loaded."
    fi
    lite_brief
    exit 0
fi

echo "--- .claude/work ---"

# Match the colon heading a FILL IN block opens with, never the bare words, so a rule that merely
# quotes them does not read as unconfigured forever.
if grep -q 'FILL IN:' "$CLAUDE_DIR/CLAUDE.md" 2>/dev/null; then
    echo "This .claude/ is not configured yet: CLAUDE.md still has FILL IN blocks. Fill them in before /start."
    exit 0
fi

resolve_owner
if is_shared && [[ -z "$OWNER_DIR" ]]; then
    echo "Unrecognised git user.email (${GIT_EMAIL:-unset}): cannot tell whose work/ directory this is."
    echo "Add it to .claude/work/owners.txt (one line), then re-run."
    exit 0
fi

# `grep -c` prints its count AND exits 1 on zero, so `|| echo 0` would print a second line.
count() { local n; n="$(grep -cE "$1" "$2" 2>/dev/null | head -1)"; echo "${n:-0}"; }

# The plan heading is read by the parser /save, /park and /done use, so the brief names the task as
# they do. A project's copy of these hooks may find no skills folder in the config dir or beside it;
# the regex in task_line stands in then.
for _pl in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/save/planlib.sh" "$(_parent "${BASH_SOURCE[0]}")/../skills/save/planlib.sh"; do
    # shellcheck source=/dev/null
    [[ -f "$_pl" ]] && { . "$_pl"; break; }
done
task_line() {  # task_line <plan.md>; a heading may have " - " or a non-ASCII dash where the colon is
    local n="" t=""
    if declare -F plan_title >/dev/null && declare -F plan_issue >/dev/null; then
        n="$(plan_issue "$1")"; t="$(plan_title "$1")"
        [[ -n "$n$t" ]] && { echo "${n:+#$n${t:+ }}$t"; return 0; }
    fi
    head -1 "$1" | tr -d '\r' | LC_ALL=C sed -E 's/^# Plan(: | - | [^ -~]+ )//'
}
counts_line() {  # counts_line <plan.md>
    echo "Open [ ]: $(count '^[[:space:]]*([-*]|[0-9]+\.) \[ \]' "$1")   Unverified [~]: $(count '^[[:space:]]*([-*]|[0-9]+\.) \[~\]' "$1")"
}

# The "Start here" block: a `**Start here:**` paragraph up to a blank line or the next bold label, or
# a `## ... Start here` section up to the next heading or bold label. At most 12 lines.
start_here() {  # start_here <handoff.md>
    tr -d '\r' 2>/dev/null < "$1" | awk '
        !p && /^\*\*Start here/      { p = 1; mode = "para"; print; next }
        !p && /^## .*Start here/     { p = 1; mode = "sect"; print; next }
        p && mode == "para" && (/^$/ || /^\*\*/)                  { exit }
        p && mode == "sect" && (/^## / || (/^\*\*/ && !/^\*\*[a-z]/)) { exit }
        p' | head -12
}

parked_lines() {  # parked_lines <parked dir> [label]
    local d blocker
    for d in "$1"/*/; do
        [[ -d "$d" ]] || continue
        # The paragraph, joined: a handoff's lines are wrapped, so the first line alone is cut off.
        # 2>/dev/null stands before the input, as in each such read in this file: bash opens
        # redirections left to right, so only then is a missing file's error silenced.
        blocker="$(tr -d '\r' 2>/dev/null < "$d/handoff.md" | awk '
            !p && /^(\*\*)?Blocked on:(\*\*)?/ { p = 1; printf "%s", $0; next }
            p && (/^$/ || /^\*\*/ || /^#/ || /^- /) { exit }
            p { printf " %s", $0 }
            END { if (p) print "" }')"
        echo "Parked${2:+ ($2)}: $(basename "$d") ${blocker:-(no blocker recorded)}"
    done
}

# The first `> ` line of a sub-repo's HANDOFF.md: where a sub-repo project's handoffs keep their status (line 1 is
# only the title).
handoff_quote() {  # handoff_quote <HANDOFF.md>
    local q
    q="$(tr -d '\r' 2>/dev/null < "$1" | grep -m1 '^>' | cut -c1-200)"
    [[ -n "$q" ]] && echo "$q"
}

# Counts that ignore the template entry at the top of issues.md / traps.md (its heading opens `### <`).
unfiled_count() {
    tr -d '\r' 2>/dev/null < "$1" | awk '
        /^### / { real = ($0 !~ /^### </) }
        real && /Filed:.*not yet/ { n++ }
        END { print n + 0 }'
}
traps_count() { tr -d '\r' 2>/dev/null < "$1" | grep -c '^### [^<]' | head -1; }

others_report() {
    local dir name cur parked owners r b d bases=("")
    # A per-repo project keeps an owner's work one level down, in a folder per sub-repo.
    if is_per_repo; then bases=(); for r in $SUB_REPOS; do bases+=("/$r"); done; fi
    # One line per owner, so a here-string: under Git Bash a `< <(...)` can read another process's data.
    owners="$(other_owners)"
    while IFS=$'\t' read -r dir name; do
        [[ -n "$dir" ]] || continue
        cur=0 parked=0
        for b in "${bases[@]}"; do
            [[ -f "$W/$dir$b/current/plan.md" ]] && cur=$((cur + 1))
            for d in "$W/$dir$b/parked"/*/; do [[ -d "$d" ]] && parked=$((parked + 1)); done
        done
        [[ "$cur" -gt 0 || "$parked" -gt 0 ]] && echo "$name: $cur current, $parked parked"
    done <<<"$owners"
}

if is_per_repo && [[ -z "$REPO" ]]; then
    # SUB_REPOS root (or inside .claude): no current repo, so report every sub-repo in turn.
    root="$(sub_root)"
    gh_dir=""
    if command -v gh >/dev/null 2>&1; then
        gh_dir="$(mktemp -d 2>/dev/null)" || gh_dir=""
        if [[ -n "$gh_dir" ]]; then
            to=(); command -v timeout >/dev/null 2>&1 && to=(timeout 15)
            for r in $SUB_REPOS; do
                slug="$(origin_slug "$root/$r")"
                [[ -n "$slug" ]] || continue
                ( "${to[@]}" gh issue list -R "$slug" --state open --limit 1000 --json number --jq length \
                    > "$gh_dir/$r" 2>/dev/null || rm -f "$gh_dir/$r" ) &
            done
            wait
        fi
    fi
    echo "No current repo here; cd into one of: $SUB_REPOS"
    for r in $SUB_REPOS; do
        base="$(work_base_for "$r")" || continue
        plan="$CLAUDE_DIR/$base/current/plan.md"
        if [[ -f "$plan" ]]; then
            echo "$r: Task: $(task_line "$plan")   $(counts_line "$plan")"
        else
            q="$(handoff_quote "$CLAUDE_DIR/$r/HANDOFF.md")"
            echo "$r: No current task.${q:+ HANDOFF.md: $q}"
        fi
        if [[ -n "$gh_dir" && -s "$gh_dir/$r" ]]; then
            echo "$r: open issues on GitHub: $(tr -d '\r\n ' < "$gh_dir/$r")"
        fi
        parked_lines "$CLAUDE_DIR/$base/parked" "$r"
    done
    [[ -n "$gh_dir" ]] && rm -rf "$gh_dir"
else
    if [[ "$WORK_CURRENT" != "work/current" ]]; then
        echo "Working dir: .claude/$WORK_CURRENT"
    fi
    plan="$CLAUDE_DIR/$WORK_CURRENT/plan.md"
    handoff="$CLAUDE_DIR/$WORK_CURRENT/handoff.md"
    if [[ -f "$plan" ]]; then
        echo "Task: $(task_line "$plan")"
        counts_line "$plan"
        if [[ "$ISSUES" != "required" ]]; then
            extra=""
            if ! is_tracker_first && [[ -f "$W/issues.md" ]]; then extra="Unfiled issues: $(unfiled_count "$W/issues.md")"; fi
            [[ -f "$W/traps.md" ]] && extra="${extra:+$extra   }Traps: $(traps_count "$W/traps.md")"
            [[ -n "$extra" ]] && echo "$extra"
        fi
        if [[ -f "$handoff" ]]; then
            [[ "$ISSUES" != "required" ]] && echo "Handoff: $(head -1 "$handoff" | tr -d '\r')"
            is_multi_machine && grep -m1 '^\*\*Machine:' "$handoff" | tr -d '\r'
            start_here "$handoff"
        fi
        lines="$(wc -l < "$plan" | tr -d ' ')"
        [[ "${lines:-0}" -gt 600 ]] && echo "plan.md is $lines lines (cap ~600). Compress completed items, or split the task."
    else
        echo "No current task."
        if [[ -n "$REPO" && -f "$CLAUDE_DIR/$REPO/HANDOFF.md" ]]; then
            q="$(handoff_quote "$CLAUDE_DIR/$REPO/HANDOFF.md")"
            echo "Current state: .claude/$REPO/HANDOFF.md${q:+: $q}"
        fi
    fi
fi

if global_traps_scan && ((${#GT_TITLE[@]})); then
    gt_here=0; for h in "${GT_HERE[@]}"; do gt_here=$((gt_here + h)); done
    echo "Global traps: $gt_here of ${#GT_TITLE[@]} apply here"
fi
# install.sh alone links the config repo's private/rules/ into the config dir's rules/, so a rule a
# pull brought loads in no session until it runs again. A config dir that is the repo itself is
# never installed into. A file of the machine's own under a rule's name stays through every
# install, so it is named apart from the ones install would link. Builtins only.
cfg_dir="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"
if [[ -n "${GT_REPO:-}" && ! "$cfg_dir" -ef "$GT_REPO" ]]; then
    unlinked=() own="" msg=""
    for f in "$GT_REPO"/private/rules/*.md; do
        [[ -f "$f" && ! "$cfg_dir/rules/${f##*/}" -ef "$f" ]] || continue
        if [[ -e "$cfg_dir/rules/${f##*/}" ]]; then own+="${own:+ }${f##*/}"; else unlinked+=("${f##*/}"); fi
    done
    ((${#unlinked[@]})) && msg="${#unlinked[@]} not linked (${unlinked[*]}); run install.sh"
    [[ -n "$own" ]] && msg+="${msg:+; }$own not loaded, this machine has its own file of that name"
    [[ -n "$msg" ]] && echo "private/rules: $msg"
fi
[[ "$ISSUES" == "required" && ! -f "$CLAUDE_DIR/spec.md" ]] && echo "No spec.md: ask the user to type /spec before any work."
if [[ "$TRACKER_CLI" == "none" ]]; then
    echo "Open issues: $(grep -l '^Status: open' "$W"/issues/*.md 2>/dev/null | wc -l | tr -d ' ')"
fi
if ! { is_per_repo && [[ -z "$REPO" ]]; } && [[ -n "$WORK_PARKED" ]]; then
    parked_lines "$CLAUDE_DIR/$WORK_PARKED"
fi
is_shared && others_report

[[ -n "$(git -C "$CLAUDE_DIR" status --short -- . 2>/dev/null)" ]] \
    && echo "Uncommitted working docs: the last session may have ended without a save."
echo "Run load before starting work."
exit 0
