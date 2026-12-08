#!/usr/bin/env bash
# What /load and /start read before they report or plan, in one call. Read-only, except the pull.
#
#     ISSUE=<n> bash read.sh load|start      # from the project (with SUB_REPOS, from the repo)
#     bash read.sh pull                      # the pull alone (load/read.sh runs it before an unpark)
#
# With MACHINES=multi and a docs repo of its own with an origin, it first runs `git pull --ff-only`
# there and prints `pull: fast-forwarded to <sha>`, `pull: up to date` or `pull: failed (<why>)`
# (READ_PULLED=1 skips it). Then, each under a `== ` header, the short sections: `== task <plan
# heading>` or `== task (none)`, then for start `branch pattern: <BRANCH_PATTERN>`; `full: <path>`, the file that holds this output uncapped (the whole
# plan, decisions.md and traps.md); handoff.md of $WORK_CURRENT whole and plan.md without its `[x]`
# and struck items (or `(none)`); load
# with MACHINES=multi, machine.sh's lines under `== machine`; issue ISSUE, else the one the plan
# heading names (planlib.sh's plan_issue), whole (TRACKER_CLI=none: work/issues/<n>-*.md; gh:
# `gh issue view`, or a line saying why not; for start a failed view is `STOP: gh issue view <n> ...
# failed: <error>. ...` and exit 1), then `blocked-by: #<m>` per open blocker or
# `blocked-by: none`, then `decision-needed: <what>` when its Solution reads `Unknown: needs
# <what>`; `project traps: <n>` and the titles; traps.sh's lines under `== global traps`; the open
# issues (at most 30) and the staging files' headings where TRACKER_FIRST=no; the `TEMPORARY (`
# markers; `git status --short` of the docs repo, then each code repo's branch and status, then
# `== <path> (<branch>)` for the linked worktree the session runs in and the one holding the plan's
# branch. Load with PEOPLE=shared: `== collaborators`, one line per other owner's branch on an
# origin (the code repos', and the docs repo's when it has one; `git ls-remote`, which fetches
# nothing, matched on BRANCH_PATTERN's `<owner>` prefix) and per open pull request they opened or
# whose head has that prefix (`gh pr list`), or `(none)`, plus a line per source it could not read.
# Last, work/collab.md's `### ` headings, then the capped tails: work/decisions.md and
# work/traps.md, 40 lines each, so a reader cut off by length loses only tails; a capped section names the command that reads the rest. With no work directory to
# read it prints one `STOP:` line and exits 1; so does a `DIVERGED` machine check, after
# `== machine`, naming both stamps.
set -uo pipefail
# Loops read pipes in this shell: under Git Bash a `< <(...)` can read another process's data.
shopt -s lastpipe
mode="${1:-load}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
from="$PWD"
# shellcheck source=env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
[[ -n "${WORK_CURRENT:-}" ]] || { if [[ "${PEOPLE:-}" == shared && -z "${OWNER_DIR:-}" ]]; then echo "STOP: git user.email '${GIT_EMAIL:-}' is not in work/owners.txt"; else echo "STOP: cd into one of: ${SUB_REPOS:-}"; fi; exit 1; }
cd "$CLAUDE_DIR" || exit 1
# shellcheck source=blockers.sh
. "$here/blockers.sh"
# shellcheck source=save/planlib.sh
. "$here/save/planlib.sh"

# Only a .claude that is its own repo is pulled: one inside the code repo would pull the code.
pull_docs() {
    [[ "${MACHINES:-single}" == multi && -e .git ]] || return 0
    git remote get-url origin >/dev/null 2>&1 || return 0
    local before out
    before="$(git rev-parse HEAD 2>/dev/null)"
    if out="$(GIT_TERMINAL_PROMPT=0 git pull --ff-only -q 2>&1)"; then
        if [[ "$(git rev-parse HEAD)" == "$before" ]]; then echo "pull: up to date"
        else echo "pull: fast-forwarded to $(git rev-parse --short HEAD)"; fi
    else
        echo "pull: failed ($(tr -d '\r' <<<"$out" | grep -v '^[[:space:]]*$' | head -1))"
    fi
}
if [[ "$mode" == pull ]]; then pull_docs; exit 0; fi
[[ -n "${READ_PULLED:-}" ]] || pull_docs

full="${TMPDIR:-/tmp}/claude-read-$mode-$(cksum <<<"$CLAUDE_DIR" | cut -d' ' -f1).txt"
raw="$full.$$"
# The sections go to $raw; on exit, the full parts of `both` go to $full and the capped parts to
# stdout, so every exit path, the DIVERGED STOP included, writes both.
if exec 4>&1 >"$raw"; then
    split_out() {
        exec >&4
        awk '$0 == "\036C" { s = 1; next } $0 == "\036E" { s = 0; next } $0 != "\036F" && !s' "$raw" > "$full"
        awk '$0 == "\036F" { s = 1; next } $0 == "\036C" { s = 0; next } $0 != "\036E" && !s' "$raw"
        rm -f "$raw"
    }
    trap split_out EXIT
else full=""; fi
# both <file> <command...>: the file whole in the full dump (nothing for an empty name), the
# command's capped form of it on stdout.
both() {
    if [[ -z "$full" ]]; then "${@:2}"; return; fi
    printf '\036F\n'; [[ -z "$1" ]] || show "$1" "$1"; printf '\036C\n'; "${@:2}"; printf '\036E\n'
}
show() { echo "== $1"; if [[ -f "$2" ]]; then tr -d '\r' < "$2"; else echo "(none)"; fi; }
# open_items <plan>: the plan without its [x] and struck items and their indented lines; headings
# and `## Open questions` stay whole.
open_items() {
    echo "== $1"; [[ -f "$1" ]] || { echo "(none)"; return 0; }
    tr -d '\r' < "$1" | awk '
        /^#/ { cut = 0; oq = ($0 ~ /^## Open questions/); print; next }
        oq || !NF { print; next }
        { match($0, /^[[:space:]]*/); ind = RLENGTH }
        cut && ind > cind { next }
        /^[[:space:]]*([-*]|[0-9]+\.) ([[][xX][]]|~~|[[].[]] ~~)/ { cut = 1; cind = ind; k++; next }
        { cut = 0; print }
        END { if (k) print "(" k " done or struck items not shown: they are in the full: file)" }'
}
# tailn <file> <n> <command>: the file's last n lines, after a line naming what reads the rest.
tailn() {
    echo "== $1 (last $2 lines)"
    [[ -f "$1" ]] || { echo "(none)"; return 0; }
    local total; total="$(wc -l < "$1" | tr -d ' ')"
    [[ "$total" -gt "$2" ]] && echo "($((total - $2)) earlier lines: $3)"
    tr -d '\r' < "$1" | tail -n "$2"
}
# The helpers run from the directory read.sh started in, never from .claude/, so env_run reuses its
# environment instead of evaluating env.sh again.
helper() { (cd "$from" && env_run "$here/$1"); }
plan="$WORK_CURRENT/plan.md"
heading=""; [[ -f "$plan" ]] && heading="$(head -1 "$plan" | tr -d '\r')"
echo "== task ${heading:-(none)}"
[[ "$mode" != start ]] || echo "branch pattern: ${BRANCH_PATTERN:-<n>-<slug>}"
[[ -z "$full" ]] || both "" echo "full: $(tool_path "$full")"
show "$WORK_CURRENT/handoff.md" "$WORK_CURRENT/handoff.md"
both "$plan" open_items "$plan"
if [[ "$mode" == load && "${MACHINES:-single}" == multi ]]; then
    echo "== machine"
    mout="$(helper load/machine.sh)"; printf '%s\n' "$mout"
    # The later sections describe this machine's checkout, not the task's: once the histories
    # diverge they would only invite carrying on, so the STOP is the last line.
    if grep -q '^DIVERGED:' <<<"$mout"; then
        stamp="$(head -1 <<<"$mout" | sed -E 's/^\*\*Machine:\*\*[[:space:]]*//; s/  \(this machine: .*\)$//')"
        host="$(head -1 <<<"$mout" | sed -E 's/^.*  \(this machine: (.*)\)$/\1/')"
        echo "STOP: DIVERGED: the handoff's stamp is '$stamp'; this machine is '$host - $(git -C "${PROJECT_DIR:-$from}" rev-parse --short HEAD 2>/dev/null || echo 'no HEAD')'. Report both and end the turn; never merge, reset or reconcile."
        exit 1
    fi
fi
n="${ISSUE:-}"; n="${n#\#}"
[[ -z "$n" ]] && n="$(plan_issue "$plan")"
echo "== issue${n:+ #$n}"
if [[ -z "$n" ]]; then echo "(none)"
elif [[ ! "$n" =~ ^[0-9]+$ ]]; then echo "(not an issue number: $n)"
else
    read_ok=0 itext=""
    # Named fields, because a plain view also asks for classic project cards, which GitHub refuses
    # an older gh, failing the whole read.
    issue_fmt='"title:\t\(.title)\nstate:\t\(.state)\nlabels:\t\([.labels[].name] | join(", "))\nnumber:\t\(.number)\n--\n\(.body)"'
    if [[ "${TRACKER_CLI:-none}" == gh ]]; then
        if [[ -z "${TRACKER_REPO:-}" ]]; then echo "(repo=NONE: no gh call; cd into a sub-repo with an origin)"
        elif ! command -v gh >/dev/null 2>&1; then echo "(gh is not installed)"
        elif itext="$(gh issue view "$n" -R "$TRACKER_REPO" --json number,title,state,labels,body -q "$issue_fmt" 2>&1)"; then itext="$(tr -d '\r' <<<"$itext")"; read_ok=1
        else
            # A failed read would show as `blocked-by: none` and pass /start's stop conditions unread.
            err="$(tr -d '\r' <<<"$itext" | grep -v '^[[:space:]]*$' | tail -1)"
            if [[ "$mode" == start ]]; then
                echo "STOP: gh issue view $n -R $TRACKER_REPO failed: $err. Report it and end the turn; no plan without the issue"
                exit 1
            fi
            echo "(gh issue view failed: $err)"
        fi
    else
        f=(work/issues/"$n"-*.md)
        if [[ -f "${f[0]}" ]]; then itext="$(tr -d '\r' < "${f[0]}")"; read_ok=1; else echo "(no work/issues/$n-*.md)"; fi
    fi
    if [[ $read_ok -eq 1 ]]; then
        printf '%s\n' "$itext"
        b="$(blockers "$n")"
        if [[ -n "$b" ]]; then sed 's/^/blocked-by: /' <<<"$b"; else echo "blocked-by: none"; fi
        # /start stops on this line before any plan or Skill call: settling it is /decide's job.
        sed -nE 's/^[[:space:]]*(\*\*)?Solution:(\*\*)?[[:space:]]*Unknown: needs[[:space:]]+//p' <<<"$itext" |
            head -1 | sed -E 's/[[:space:]*]+$//; s/^/decision-needed: /'
    fi
fi
echo "== work/traps.md"
if [[ -f work/traps.md ]]; then
    echo "project traps: $(grep -c '^### [^<]' work/traps.md)"; grep '^### [^<]' work/traps.md | tr -d '\r'
else echo "project traps: 0"; fi
echo "== global traps"
helper traps.sh
echo "== open issues"
if [[ "${TRACKER_CLI:-none}" == gh ]]; then
    if [[ -z "${TRACKER_REPO:-}" ]]; then echo "(repo=NONE: no gh call; cd into a sub-repo with an origin)"
    elif ! command -v gh >/dev/null 2>&1; then echo "(gh is not installed)"
    else gh issue list -R "$TRACKER_REPO" --state open --limit 30 2>&1 | tr -d '\r'; fi
    if [[ "${TRACKER_FIRST:-yes}" == no ]]; then
        for f in work/issues.md work/hotfixes.md work/deferred.md; do
            [[ -f "$f" ]] && { echo "-- $f"; grep -n '^### [^<]' "$f" | tr -d '\r'; }
        done
    fi
else
    open="$(grep -l '^Status: open' work/issues/*.md 2>/dev/null)"
    if [[ -z "$open" ]]; then echo "(none)"
    else
        k="$(wc -l <<<"$open" | tr -d ' ')"; echo "open issues: $k"; head -n 30 <<<"$open"
        [[ "$k" -gt 30 ]] && echo "($((k - 30)) more: grep -l '^Status: open' work/issues/*.md)"
    fi
fi

repos=("${PROJECT_DIR:-$PWD}")
if [[ -n "${SUB_REPOS:-}" ]]; then
    base="$(cd "$(pwd -P)/.." && pwd)"; repos=(); for r in $SUB_REPOS; do repos+=("$base/$r"); done
fi
# claude_resolve maps a linked worktree to its main checkout, whose status says nothing about the
# task's work: the session's own worktree and the one holding the plan's branch are added.
wts=()
add_wt() { local w; for w in "${wts[@]}"; do [[ "$w" -ef "$1" ]] && return 0; done; for w in "${repos[@]}"; do [[ "$w" -ef "$1" ]] && return 0; done; wts+=("$1"); }
if dirs="$(git -C "$from" rev-parse --path-format=absolute --git-dir --git-common-dir 2>/dev/null)" && [[ "$(sed -n 1p <<<"$dirs")" != "$(sed -n 2p <<<"$dirs")" ]]; then
    add_wt "$(cd "$from" && cd "./$(git rev-parse --show-cdup)" && pwd)"
fi
pb="$(plan_branch "$plan")"
branch_only=()
if [[ -n "$pb" ]]; then
    for d in "${repos[@]}"; do
        p="$(plan_worktree "$d" "$pb")"
        if [[ -n "$p" ]]; then add_wt "$p"
        elif git -C "$d" rev-parse --verify --quiet "refs/heads/$pb" >/dev/null; then branch_only+=("$d"); fi
    done
fi
echo "== TEMPORARY markers"
found=0
for d in "${repos[@]}" "${wts[@]}"; do
    out="$(git -C "$d" grep -n 'TEMPORARY (' -- . 2>/dev/null)" && [[ -n "$out" ]] && { echo "-- $(tool_path "$d")"; echo "$out"; found=1; }
done
for d in "${branch_only[@]}"; do
    out="$(git -C "$d" grep -n 'TEMPORARY (' "$pb" -- 2>/dev/null)" && [[ -n "$out" ]] && { echo "-- $(tool_path "$d") (branch $pb, committed)"; echo "$out"; found=1; }
done
[[ $found -eq 1 ]] || echo "(none)"
echo "== docs repo status"
git status --short 2>/dev/null || echo "(not a git repo)"
for d in "${repos[@]}" "${wts[@]}"; do
    echo "== $(tool_path "$d") ($(git -C "$d" branch --show-current 2>/dev/null || echo 'not a git repo'))"
    git -C "$d" status --short 2>/dev/null
done

if [[ "$mode" == load && "${PEOPLE:-solo}" == shared ]]; then
    echo "== collaborators"
    pat="${BRANCH_PATTERN:-}"
    # One line per other owner: dir, branch prefix and name, with a unit separator between them. The
    # prefix is empty when BRANCH_PATTERN does not start with text naming the owner, and a read
    # split on tabs would merge that empty field away.
    owners="$(tr -d '\r' < work/owners.txt 2>/dev/null | awk -v me="${OWNER_DIR:-}" '
        { sub(/[[:space:]]+#.*$/, ""); sub(/^[[:space:]]*#.*$/, ""); gsub(/\t/, " "); sub(/^ +/, "") }
        $0 == "" || $2 == "" || seen[$2]++ || $2 == me { next }
        { name = ""; for (i = 3; i <= NF; i++) name = name (i > 3 ? " " : "") $i; print $2 "\t" (name == "" ? $2 : name) }' |
        while IFS=$'\t' read -r dir name; do
            p=""; [[ "$pat" == *"<owner>"* ]] && { p="${pat//<owner>/$dir}"; p="${p%%<*}"; }
            printf '%s\037%s\037%s\n' "$dir" "$p" "$name"
        done)"
    items=0
    first_line() { tr -d '\r' | grep -v '^[[:space:]]*$' | head -1; }
    if [[ -z "$owners" ]]; then echo "(no other owner in work/owners.txt)"
    else
        if [[ "$pat" != *"<owner>"* ]]; then echo "branches: not read (BRANCH_PATTERN '$pat' names no <owner>)"
        elif [[ "${pat%%<owner>*}" == *"<"* ]]; then echo "branches: not read (BRANCH_PATTERN '$pat' has a placeholder before <owner>, so no prefix names the owner)"
        else
            bdirs=("${repos[@]}")
            [[ -e .git ]] && git remote get-url origin >/dev/null 2>&1 && bdirs+=("$CLAUDE_DIR")
            for d in "${bdirs[@]}"; do
                git -C "$d" remote get-url origin >/dev/null 2>&1 || { echo "branches: $(tool_path "$d") has no origin"; continue; }
                if ! heads="$(GIT_TERMINAL_PROMPT=0 git -C "$d" ls-remote --heads origin 2>&1)"; then
                    echo "branches: $(tool_path "$d"): ls-remote failed ($(first_line <<<"$heads"))"; continue
                fi
                printf '%s\n' "$heads" | tr -d '\r' | while IFS=$'\t' read -r _ ref; do
                    b="${ref#refs/heads/}"
                    while IFS=$'\037' read -r _ p name; do
                        [[ -n "$p" && "$b" == "$p"* ]] && { echo "branch $b ($name) in $(tool_path "$d")"; items=$((items + 1)); break; }
                    done <<<"$owners"
                done
            done
        fi
        prrepos=(); [[ -n "${TRACKER_REPO:-}" ]] && prrepos+=("$TRACKER_REPO")
        if [[ -e .git ]] && url="$(git remote get-url origin 2>/dev/null)" && [[ "$url" =~ github\.com[:/]([^/:]+/[^/:]+)$ ]]; then
            s="${BASH_REMATCH[1]%.git}"; [[ "$s" == "${TRACKER_REPO:-}" ]] || prrepos+=("$s")
        fi
        if [[ "${TRACKER_CLI:-none}" != gh ]]; then echo "pull requests: not read (TRACKER_CLI=${TRACKER_CLI:-none})"
        elif ! command -v gh >/dev/null 2>&1; then echo "pull requests: not read (gh is not installed)"
        elif [[ ${#prrepos[@]} -eq 0 ]]; then echo "pull requests: not read (repo=NONE: no gh call)"
        else
            for r in "${prrepos[@]}"; do
                if ! prs="$(gh pr list -R "$r" --state open --limit 100 --json number,headRefName,author,title \
                        --jq '.[] | [.number, .headRefName, .author.login, .title] | @tsv' 2>&1)"; then
                    echo "pull requests: $r: gh failed ($(first_line <<<"$prs"))"; continue
                fi
                printf '%s\n' "$prs" | tr -d '\r' | while IFS=$'\t' read -r num head login title; do
                    [[ -n "$num" ]] || continue
                    while IFS=$'\037' read -r dir p name; do
                        if [[ "$login" == "$dir" || ( -n "$p" && "$head" == "$p"* ) ]]; then
                            echo "pr #$num $head by $login ($name) in $r: $title"; items=$((items + 1)); break
                        fi
                    done <<<"$owners"
                done
            done
        fi
        [[ $items -gt 0 ]] || echo "(none)"
    fi
fi

if [[ -f work/collab.md ]]; then
    echo "== work/collab.md (### headings)"
    # An item closes on its `*#<n> - raised ...*` line, which may have a middle dot for the dash;
    # any text after that line is a reply. A file without these lines gets bare headings.
    tr -d '\r' < work/collab.md | awk '
        function flush() { if (h != "") print h (closed ? (reply ? " -> reply at line " reply : " -> no reply") : ""); }
        /^### / { flush(); h = NR ":" $0; closed = 0; reply = 0; n++; next }
        /^##? / { flush(); h = ""; next }
        h != "" && /^\*#[0-9]+ [^ ]+ raised / { closed = 1; next }
        h != "" && closed && !reply && NF { reply = NR }
        END { flush(); if (!n) print "(no ### headings)" }'
fi
both work/decisions.md tailn work/decisions.md 40 "grep -n '^## ' work/decisions.md, then read the entry"
if [[ -f work/traps.md ]]; then both work/traps.md tailn work/traps.md 40 "read the trap by its title above"; fi
exit 0
