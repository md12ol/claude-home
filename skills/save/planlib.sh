#!/usr/bin/env bash
# Helpers for the save, park and done scripts: what a plan names, the issue log, line endings.
# Source it; do not run it.
#
#     . "<skills>/save/planlib.sh"
#     plan_title <plan.md>                     # the heading's objective, without `# Plan:` or `#<n>`
#     plan_issue <plan.md>                     # <n> when the objective opens with `#<n>`, or nothing
#     plan_branch <plan.md>                    # the task branch, or nothing
#     plan_slug <plan.md>                      # `<slug> from=branch|heading`
#     slug_ok <slug>                           # true when park/move.sh may park and load/unpark.sh find it
#     plan_issue_file <docs> <plan.md>         # work/issues/<n>-*.md, relative to <docs>, or nothing
#     blocked_on <handoff.md>                  # the `Blocked on:` paragraph without its label, or nothing
#     docs_in_code_repo <docs>                 # true when the code repo tracks <docs>, its work/ not ignored
#     plan_worktree <repo> <branch>            # the worktree of <repo> holding <branch>, or nothing
#     repo_main <repo>                         # origin/HEAD's branch, else main, else master
#     push_docs_main <repo>                    # pushes HEAD from main only: `pushed` or `not pushed: <why>`
#     merged_by <repo> <branch>                # the merge commit on main whose later parent is the branch tip
#     issue_log <file> <line> [<closed date>]  # appends the log line; with a date, closes the issue
#     eol_report <repo>                        # the staged files whose line endings changed
#     plan_mark <plan.md> <match> <x|~| > [<note>]   # sets the task's marker, appends the note
#     plan_append <plan.md> <match> <line>     # adds the line under the task (end of file: match '')

# The heading is line 1: `# Plan: <objective>`, where ` - ` or an em dash may stand for the colon.
# Only a `#<n>` opening the objective is the task's own issue: `# Plan: fix the crash from
# #12` names that issue only in passing, and closing it at /done would close the wrong issue.
_plan_heading() { [[ -f "$1" ]] && head -n1 "$1" | tr -d '\r' | LC_ALL=C sed -nE 's/^# Plan(:| -| [^ -~]+)[[:space:]]*//p'; }
plan_title() { _plan_heading "$1" | sed -E 's/^#[0-9]+([[:space:]]+|$)//'; }
plan_issue() { _plan_heading "$1" | sed -nE 's/^#([0-9]+)([[:space:]].*)?$/\1/p'; }

# The first of: a `Branch:` line (bold or not, the name in backticks or bare), a `Create branch` or
# `Created branch` list item, `the`, `a` or `a new` allowed before `branch` (a list item only, so
# prose that mentions a branch is not read), a task opening `Branch`; ticking a task may rewrite its
# wording to the last two, so all three are read.
plan_branch() {
    [[ -f "$1" ]] || return 0
    tr -d '\r' < "$1" | awk '
        function name(s) { sub(/^[^`]*`/, "", s); sub(/`.*/, "", s); return s }
        b == "" && /^[[:space:]]*(\*\*)?Branch:(\*\*)?[[:space:]]+[^[:space:]]/ {
            s = $0; sub(/^[[:space:]]*(\*\*)?Branch:(\*\*)?[[:space:]]+/, "", s)
            if (s ~ /^`/) b = name(s); else { sub(/[[:space:]].*/, "", s); b = s }
        }
        c == "" && /^[[:space:]]*([-*]|[0-9]+\.) .*[Cc]reated? (the |a |a new |new )?branch `[^`]+`/ { s = $0; sub(/.*[Cc]reated? (the |a |a new |new )?branch /, "", s); c = name(s) }
        t == "" && /^[[:space:]]*[-*] \[.\] (\*\*)?Branch:?(\*\*)? `[^`]+`/ { t = name($0) }
        END { print (b != "" ? b : (c != "" ? c : t)) }' | sed '/^$/d'
}

# The archive and park slug: the branch without its <n>- prefix, and without its <owner>_ prefix
# where BRANCH_PATTERN has one or is unset, else the objective; lowercase [a-z0-9-]. Under any
# other pattern a first word ending in an underscore is part of the name.
plan_slug() {
    local b pre='[0-9]+-'
    [[ -f "$1" ]] || return 0
    [[ "${BRANCH_PATTERN-<owner>_}" != *"<owner>_"* ]] || pre+='|[A-Za-z0-9]+_'
    b="$(plan_branch "$1")"
    if [[ -n "$b" ]]; then echo "$(printf '%s\n' "${b##*/}" | sed -E "s/^($pre)//" | _slugify) from=branch"
    else echo "$(plan_title "$1" | _slugify) from=heading"; fi
}
_slugify() { tr 'A-Z_ ' 'a-z--' | tr -cd 'a-z0-9-' | sed -E 's/-+/-/g; s/^-|-$//g'; }
# A slug is one directory name under parked/: never `.`, `..`, a path or a name with a space.
slug_ok() { [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; }

plan_issue_file() {
    local n f
    n="$(plan_issue "$2")"
    [[ -n "$n" ]] || return 0
    for f in "$1"/work/issues/"$n"-*.md; do [[ -f "$f" ]] && { echo "${f#"$1"/}"; return 0; }; done
}

# The paragraph is bold or plain, its wrapped lines joined by a space; it ends at a blank line or
# one opening with `**`, `#` or `- `. park/stamp.sh and load/unpark.sh remove it by the same rule.
blocked_on() {
    [[ -f "$1" ]] || return 0
    tr -d '\r' < "$1" | awk '
        !p && /^(\*\*)?Blocked on:(\*\*)?/ { p = 1; sub(/^(\*\*)?Blocked on:(\*\*)? */, ""); printf "%s", $0; next }
        p && (/^$/ || /^\*\*/ || /^#/ || /^- /) { exit }
        p { printf " %s", $0 }
        END { if (p) print "" }'
}

# Asked of a <docs> with no .git of its own: docs the code repo tracks are committed with the code,
# never by a save. The code repo is the string parent, not <docs>/.., which a .claude junction
# resolves into another repo.
docs_in_code_repo() {
    local code="${1%/*}"
    git -C "$code" ls-files --error-unmatch -- .claude >/dev/null 2>&1 && ! git -C "$code" check-ignore -q .claude/work
}

# The path as `cd` spells it, so it compares with PROJECT_DIR: git prints C:/... on Windows.
plan_worktree() {
    local p="" line
    [[ -n "$2" ]] || return 0
    git -C "$1" worktree list --porcelain 2>/dev/null | tr -d '\r' | while IFS= read -r line; do
        case "$line" in
            "worktree "*) p="${line#worktree }" ;;
            "branch refs/heads/$2") (cd -- "$p" 2>/dev/null && pwd); return 0 ;;
        esac
    done
    return 0
}

repo_main() {
    local m
    m="$(git -C "$1" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')"
    [[ -n "$m" ]] || { git -C "$1" rev-parse --verify --quiet refs/heads/main >/dev/null && m=main || m=master; }
    echo "$m"
}

# A docs repo is read on another machine, which looks only at main: a park or unpark left
# unpushed, or pushed from another branch, is invisible there.
push_docs_main() {
    local out b main
    git -C "$1" remote get-url --push origin >/dev/null 2>&1 || { echo "not pushed: no origin"; return 0; }
    b="$(git -C "$1" branch --show-current)" main="$(repo_main "$1")"
    [[ "$b" == "$main" ]] || { echo "not pushed: on ${b:-a detached HEAD}, not $main"; return 0; }
    if out="$(GIT_TERMINAL_PROMPT=0 git -C "$1" push -q origin HEAD 2>&1)"; then echo "pushed"
    else echo "not pushed: $(tr -d '\r' <<<"$out" | grep -v '^[[:space:]]*$' | head -1)"; fi
}

# Only a merge commit counts: a branch just cut from main has no commits of its own and is an
# ancestor of main too, so ancestry alone would call untouched work merged.
merged_by() {
    local tip
    tip="$(git -C "$1" rev-parse --quiet --verify "refs/heads/$2" 2>/dev/null)" || return 0
    git -C "$1" rev-list --merges --parents --ancestry-path "$tip..$(repo_main "$1")" 2>/dev/null |
        awk -v t="$tip" '{ for (i = 3; i <= NF; i++) if ($i == t) { print substr($1, 1, 7); exit } }'
}

# Rewrites through awk in the file's own line ending, because `sed -i` on Git Bash turns CRLF to LF.
issue_log() {
    local f="$1" line="$2" closed="${3:-}" eol=$'\n' tmp
    [[ $(tr -cd '\r' < "$f" | wc -c) -gt 0 ]] && eol=$'\r\n'
    tmp="$(mktemp)"
    # The line goes after the last non-blank line of `## Log`, before any section that follows it;
    # with no `## Log`, at the end. It comes through the environment, since awk -v eats backslashes.
    PL_LINE="$line" awk -v closed="$closed" -v eol="$eol" '
        BEGIN { line = ENVIRON["PL_LINE"] }
        { sub(/\r$/, "") }
        closed != "" && /^Status:/ && !/^Status: *closed/ { sub(/^Status: *[^ |]*/, "Status: closed " closed) }
        { l[NR] = $0 }
        /^## Log[[:space:]]*$/ { lg = NR; at = NR; next }
        lg && !end && /^##? / { end = NR }
        lg && !end && $0 != "" { at = NR }
        END {
            if (!lg || !end) at = NR
            for (i = 1; i <= NR; i++) { printf "%s%s", l[i], eol; if (i == at) printf "%s%s", line, eol }
            if (NR == 0) printf "%s%s", line, eol
        }' "$f" > "$tmp" && cat "$tmp" > "$f"; rm -f "$tmp"
}

# Prints `EOL ONLY: <file>` for each staged file whose change is its line endings alone, and
# `EOL CHANGED: <file> (<a> added, <d> deleted besides)` for one whose line endings changed with its
# content: its --numstat differs from its --ignore-cr-at-eol --numstat.
eol_report() {
    awk -F'\t' '
        FILENAME == ARGV[1] { s[$3] = $1 FS $2; next }
        !($3 in s) { print "EOL ONLY: " $3; next }
        s[$3] != $1 FS $2 { split(s[$3], x, FS); print "EOL CHANGED: " $3 " (" x[1] " added, " x[2] " deleted besides)" }' \
        <(git -C "$1" diff --cached --numstat --no-renames --ignore-cr-at-eol) \
        <(git -C "$1" diff --cached --numstat --no-renames)
}

# The task lines holding <match> (a fixed string) as `<n>:<line>`, CR stripped. The match comes
# through the environment, since awk -v eats backslashes.
_plan_tasks() {
    tr -d '\r' < "$1" | PL_MATCH="$2" awk 'BEGIN { m = ENVIRON["PL_MATCH"] } /^[[:space:]]*([-*]|[0-9]+\.) \[.\] / && index($0, m) { print NR ":" $0 }'
}

# The line number of the one task line holding <match>; otherwise `NO MATCH: ...`, or `AMBIGUOUS:
# ...` and the candidates, and a failure, so nothing is edited on a guess.
_plan_one() {
    local hits n
    [[ -f "$1" ]] || { echo "NO PLAN: $1"; return 1; }
    hits="$(_plan_tasks "$1" "$2")"
    n="$(grep -c . <<<"$hits")"
    if [[ $n -eq 0 ]]; then echo "NO MATCH: no task line in $1 holds '$2'; nothing changed"; return 1; fi
    if [[ $n -gt 1 ]]; then echo "AMBIGUOUS: $n task lines in $1 hold '$2'; nothing changed"; sed 's/^/  /' <<<"$hits"; return 1; fi
    echo "${hits%%:*}"
}

# Each line keeps its own ending and a new line takes the first line's, because `sed -i` on Git
# Bash turns a CRLF plan LF. The text comes through the environment, since awk -v eats backslashes.
# Prints `<n>: <the line written>`.
_plan_rewrite() {
    local f="$1" tmp
    shift
    tmp="$(mktemp)"
    awk -v BINMODE=3 -v rep="$tmp.rep" -v today="$(date +%Y-%m-%d)" "$@" '
        BEGIN { note = ENVIRON["PL_NOTE"]; add = ENVIRON["PL_ADD"]; eol = "\n" }
        NR == 1 && /\r$/ { eol = "\r\n" }
        { cr = sub(/\r$/, ""); end = cr ? "\r\n" : "\n" }
        mode == "mark" && NR == at {
            # The note of a [~] tick follows its stamp, so a new note replaces it with the stamp.
            sub(/\[.\]/, "[" mark "]")
            if (note != "") sub(/ *\(unverified since [0-9-]+\).*$/, ""); else sub(/ *\(unverified since [0-9-]+\)/, "")
            if (mark == "~") $0 = $0 " (unverified since " today ")"
            if (note != "") $0 = $0 " " note
            print NR ": " $0 > rep
        }
        mode == "append" && !done && at > 0 && NR > at && ($0 ~ /^[[:space:]]*$/ || (match($0, /^[[:space:]]*/) && RLENGTH < pad)) {
            printf "%s%s", add, eol; print NR ": " add > rep; done = 1
        }
        { printf "%s%s", $0, end }
        END { if (mode == "append" && !done) { printf "%s%s", add, eol; print NR + 1 ": " add > rep } }' "$f" > "$tmp" && cat "$tmp" > "$f"
    cat "$tmp.rep" 2>/dev/null; rm -f "$tmp" "$tmp.rep"
}

plan_mark() {
    local at
    [[ "$3" == x || "$3" == "~" || "$3" == " " ]] || { echo "BAD MARK: '$3'; use x, ~ or a space"; return 1; }
    at="$(_plan_one "$1" "$2")" || { printf '%s\n' "$at"; return 1; }
    echo "MARKED $(PL_NOTE="${4:-}" _plan_rewrite "$1" -v mode=mark -v at="$at" -v mark="$3")"
}

# Under the task, after its continuation lines (those indented as far as its text), indented to
# its text so markdown keeps the line inside the item.
plan_append() {
    local at=0 pad=0 add="$3" item
    [[ -f "$1" ]] || { echo "NO PLAN: $1"; return 1; }
    if [[ -n "$2" ]]; then
        at="$(_plan_one "$1" "$2")" || { printf '%s\n' "$at"; return 1; }
        item="$(tr -d '\r' < "$1" | sed -n "${at}p")"
        pad="$(sed -E 's/^([[:space:]]*([-*]|[0-9]+\.) ).*/\1/' <<<"$item" | tr -d '\n' | wc -c)"
        [[ "$add" =~ ^[[:space:]] ]] || add="$(printf '%*s' "$pad" '')$add"
    fi
    echo "APPENDED $(PL_ADD="$add" _plan_rewrite "$1" -v mode=append -v at="$at" -v pad="$pad")"
}
