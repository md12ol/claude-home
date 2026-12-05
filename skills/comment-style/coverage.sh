#!/usr/bin/env bash
# Which comment audit a project uses and which files it reads, for comment-style/run.sh and
# check/run.sh and the commit hook's audit, so none reports a file its audit never read as clean,
# and all three pick and run the files the same way. Source it; it defines AUDIT_CODE_EXT and the
# functions below and runs nothing.
#
#     . coverage.sh; audit_pick "$CLAUDE_DIR" <fallback audit>; audit_changed <dir>
#     for f in "${AUDIT_FILES[@]}"; do audit_covers "$f" && audit_one <dir> "$f" || audit_not_covered "$f"; done

# The files either script audits: those with one of these extensions. Read by the scripts that source this.
# shellcheck disable=SC2034
AUDIT_CODE_EXT='py|sh|bash|toml|yaml|yml|rb|conf|rs|c|h|cpp|go|java|js|mjs|cjs|ts|tsx|jsx|css|kt|swift|html|sql|lua|hs'

# audit_pick <docs dir> <fallback audit>: sets AUDIT to <docs dir>/checks/comment_audit.sh where it
# exists, else to <fallback>, and AUDIT_EXTS to the extensions AUDIT reads, from each `<file.ext>` in
# its first 30 lines (its usage line); "" means every language.
audit_pick() {
    AUDIT="$2"; AUDIT_EXTS=""
    if [[ -n "$1" && -f "$1/checks/comment_audit.sh" ]]; then
        AUDIT="$1/checks/comment_audit.sh"
        AUDIT_EXTS="$(head -n 30 "$AUDIT" | grep -oE '<[A-Za-z_]+\.[A-Za-z0-9]+>' | sed -E 's/.*\.([A-Za-z0-9]+)>/\1/' | sort -u | paste -sd' ' -)"
    fi
}

# audit_covers <file>: AUDIT reads <file>.
audit_covers() { [[ -z "$AUDIT_EXTS" || " $AUDIT_EXTS " == *" ${1##*.} "* ]]; }

# audit_code <dir> <file>: <file> exists under <dir> and is a code file the audit looks at at all.
audit_code() { [[ -f "$1/$2" && "$2" =~ \.($AUDIT_CODE_EXT)$ ]]; }

# audit_changed <dir> [<ref>...]: sets AUDIT_FILES to the code files of <dir> changed against the
# merge base of HEAD with the first ref that has one (origin/HEAD, origin/main, main, master by
# default), committed or not, untracked included. Sets AUDIT_BASE to that merge base, or HEAD when
# none resolves, and AUDIT_BASE_NOTE to a line saying so when refs were given. Call it directly,
# never in a pipe or $(...), or the variables are lost.
audit_changed() {
    local dir="$1" ref f refs tmp; shift
    refs=("$@"); ((${#refs[@]})) || refs=(origin/HEAD origin/main main master)
    AUDIT_BASE="" AUDIT_BASE_NOTE="" AUDIT_FILES=()
    for ref in "${refs[@]}"; do
        AUDIT_BASE="$(git -C "$dir" merge-base HEAD "$ref" 2>/dev/null)" && break
    done
    if [[ -z "$AUDIT_BASE" ]]; then
        (($#)) && AUDIT_BASE_NOTE="note: --base $* does not resolve here; the audit compares with HEAD"
        AUDIT_BASE=HEAD
    fi
    # Through a file: under Git Bash a `< <(...)` can read another process's data, and a long list
    # would hang a here-string.
    tmp="$(mktemp)" || return 0
    { git -C "$dir" diff --name-only --diff-filter=d "$AUDIT_BASE" 2>/dev/null
      git -C "$dir" ls-files --others --exclude-standard 2>/dev/null; } | sort -u >"$tmp"
    while IFS= read -r f; do audit_code "$dir" "$f" && AUDIT_FILES+=("$f"); done <"$tmp"
    rm -f "$tmp"
}

# audit_one <dir> <file> [<seconds>]: runs AUDIT on <file> from <dir>, output and errors together,
# under the UTF-8 locale its patterns need (under a C locale grep -P refuses each rule, and every
# file reads clean), and under
# a time limit when <seconds> is given and `timeout` exists. Its exit status is the audit's (124 on
# the limit).
audit_one() {
    local to=()
    [[ -n "${3:-}" ]] && command -v timeout >/dev/null 2>&1 && to=(timeout "$3")
    (cd "$1" && LC_ALL=C.UTF-8 ${to[@]+"${to[@]}"} bash "$AUDIT" "$2" 2>&1)
}

# audit_not_covered <file>: the line that names a file AUDIT does not read; the caller has sourced
# env-lib.sh, whose tool_path spells AUDIT for the file tools.
audit_not_covered() { printf 'not covered: %s (%s reads .%s only)\n' "$1" "$(tool_path "$AUDIT")" "${AUDIT_EXTS// / .}"; }
