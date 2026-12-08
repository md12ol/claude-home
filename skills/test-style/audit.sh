#!/usr/bin/env bash
# Reports the test shapes the test-style skill cuts by default, in shell test files.
#
#     bash audit.sh <tests.sh>...
#
# Prints `cannot read: <file>` for a file it cannot open, `not covered: <file> (...)` for a file
# that is not shell (no .sh name, no sh or bash shebang), `audit: <file>:<line> <reason>` per hit,
# then `test-style: clean`, `test-style: <n> hits`, or `test-style: nothing covered` when no file
# given was shell. Heuristic: a hit costs a glance, never a failed build. It exits 0 on findings
# and 1 only when no file is given or one can't be read, after auditing the others.
# A check whose reason carries the `bit` tag is looked up in the test ledger of the file's repo:
# no `### <check name>` entry under `## <file>` there is a hit. A file with such checks and no
# section in the ledger gets one `note: <file> has <n> checks tagged bit and no section in
# <ledger>` line, which is no hit; a repo with no ledger gets nothing.

set -uo pipefail

(($# > 0)) || { echo "usage: audit.sh <tests.sh>..." >&2; exit 1; }

# ledger_of <file>: sets led to the test ledger of the repo the file is in, or "" where the file is
# in no repo or the ledger does not exist, and key to the file's path in that repo. A repo with a
# private/ folder keeps its ledger there; any other keeps it in the config dir. A path may come
# with backslashes, as Windows writes it.
ledger_of() {
    local p="${1//\\//}" d
    led="" key=""
    [[ "$p" == /* || "$p" == [A-Za-z]:/* ]] || p="$PWD/$p"
    [[ "$p" != *..* ]] || p="$(cd "${p%/*}" 2>/dev/null && pwd)/${p##*/}"
    d="${p%/*}"
    while [[ ! -e "$d/.git" ]]; do
        [[ "$d" == */* ]] || return 0
        d="${d%/*}"
    done
    key="${p#"$d"/}"
    if [[ -d "$d/private" ]]; then led="$d/private/test-notes.md"
    else led="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}/test-notes.md"; led="${led//\\//}"; fi
    [[ -f "$led" ]] || led=""
}

hits=0 covered=0 unread=0
for f in "$@"; do
    [[ -f "$f" && -r "$f" ]] || { echo "cannot read: $f"; unread=1; continue; }
    # The shapes below are shell; a file in another language would read as clean having been read for nothing.
    if [[ "$f" != *.sh && ! "$(head -n1 "$f")" =~ ^#!.*/(env[[:space:]]+)?(ba)?sh([[:space:]]|$) ]]; then
        echo "not covered: $f (audit.sh reads shell test files only)"; continue
    fi
    covered=$((covered + 1))
    ledger_of "$f"
    # Two passes over the file: the first only learns whether it has a fixture template. The paths
    # go in through the environment: awk reads a backslash in a -v value as an escape.
    found="$(TS_FILE="$f" TS_LEDGER="$led" TS_SECTION="$key" awk '
        BEGIN { file = ENVIRON["TS_FILE"]; ledger = ENVIRON["TS_LEDGER"]; section = ENVIRON["TS_SECTION"] }
        function hit(n, why) { printf "audit: %s:%d %s\n", file, n, why }
        # The first argument of a check on the line, as written between its quotes; sets ischeck.
        function check_name(s,    i, q, c, name) {
            ischeck = match(s, /(^|[;&|{(]|[[:space:]](do|then|else))[[:space:]]*(check|check_has)[[:space:]]+["'"'"']/)
            if (!ischeck) return ""
            i = RSTART + RLENGTH - 1; q = substr(s, i, 1); name = ""
            for (i++; i <= length(s); i++) {
                c = substr(s, i, 1)
                if (c == q) break
                if (c == "\\" && q == "\"") c = c substr(s, ++i, 1)
                name = name c
            }
            return name
        }
        # Reads the section of this file from the ledger, at the first check that needs it: sets
        # sectioned where the ledger has one, and entry[] for each heading with a line under it.
        function read_ledger(    l, on, h) {
            ledger_read = 1
            while ((getline l < ledger) > 0) {
                sub(/\r$/, "", l)
                if (l ~ /^## /) { on = (l == "## " section); h = ""; if (on) sectioned = 1 }
                else if (on && l ~ /^### /) h = substr(l, 5)
                else if (h != "" && l ~ /[^[:space:]]/) entry[h] = 1
            }
            close(ledger)
        }
        { sub(/\r$/, "") }
        NR == FNR { if ($0 ~ /test-lib\.sh|^[[:space:]]*(repo|proj|fixture_[A-Za-z0-9_]*)[[:space:]]*\(\)/) tmpl = 1; next }
        doc != "" { if ($0 ~ "^[[:space:]]*" doc "$") doc = ""; next }
        # A here-string (<<<) opens no heredoc, and neither does a comment that names one.
        !/^[[:space:]]*#/ && match($0, /(^|[^<])<<-?[[:space:]]*["'"'"']?[A-Za-z_][A-Za-z0-9_]*/) {
            doc = substr($0, RSTART, RLENGTH); sub(/^[^<]?<<-?[[:space:]]*["'"'"']?/, "", doc); docline = FNR
        }
        /^[[:space:]]*$/ { guarded = 0; bit = 0; owed = 0; reasons = 0; next }
        /^[[:space:]]*# guards[^:]*:[[:space:]]*$/ { hit(FNR, "`# guards:` with no reason after it"); guarded = 1; next }
        # A reason line that opens a new run of comments is for another check than the tag above it.
        /^[[:space:]]*# guards[^:]*:/ { guarded = 1; bit = 0; if (!reasons) owed = 0 }
        # A check that already bit meets the keep bar whatever it reads, and the first check under
        # the tag owes the ledger its incident. The tag may stand on a line the reason wraps onto.
        /^[[:space:]]*#/ { if (guarded && $0 ~ /[(|;][[:space:]]*bit[[:space:]]*[)|;]/) bit = owed = 1; reasons = 1; next }
        { reasons = 0 }
        /^[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)/ {
            fn = $0; sub(/[[:space:]]*\(\).*/, "", fn)
            builder = fn ~ /^(repo|proj|_proj_new|fixture_.*|make_.*)$/
            oneline = $0 ~ /}[[:space:]]*(#.*)?$/
        }
        /^}/ { builder = 0 }
        { name = check_name($0) }
        ischeck && !guarded { hit(FNR, "check with no `# guards:` line above it or its block") }
        ischeck && owed {
            owed = 0
            if (ledger != "" && !ledger_read) read_ledger()
            if (ledger != "" && !sectioned) unsectioned++
            else if (ledger != "" && !(name in entry)) hit(FNR, "tagged bit with no entry in the test ledger: write the incident under `### " name "` in the `## " section "` section of " ledger)
        }
        { quiet = $0; gsub(/[0-9&]?>[[:space:]]*\/dev\/null/, "", quiet); writes = quiet ~ /[^0-9&-]>>?[[:space:]]*[^&[:space:]]/ }
        # A line that writes a file or copies one builds a fixture, even from the repo'"'"'s own .md.
        !writes && !bit && !/^[[:space:]]*(cp|ln) / && /(ROOT_DIR\}?|here\}?|\))\/[^"[:space:]]*\.md/ {
            hit(FNR, "reads a .md file'"'"'s wording: test behaviour, not sentences")
        }
        tmpl && !builder && /(^|[;&|({]|[[:space:]](then|do|else))[[:space:]]*git( -C [^ ]+)? init([[:space:]]|$)/ && !/--bare/ {
            hit(FNR, "git init per case: copy the template (repo, proj or a fixture_ builder)")
        }
        # Anything but a check or a capture into a variable may change the fixture, so a rerun after it is no repeat.
        writes || /(^|;|&&)[[:space:]]*cd[[:space:]]|sed -i|git[^|;]* (init|commit|checkout|switch|add|rm|mv|reset|branch|worktree|config|merge|tag|stash|update-ref|push|pull|fetch|remote)([^A-Za-z]|$)|^[[:space:]]*[A-Z_][A-Z0-9_]*=/ ||
        (/^[[:space:]]*[a-z_][a-z0-9_]*([[:space:]]|$)/ && !/^[[:space:]]*(check|check_has|has|capture|run_skill|run_skill_env|echo|local|if|then|else|elif|fi|for|while|do|done|case|esac)([[:space:]]|$)/) {
            split("", seen)
        }
        match($0, /(run_skill_env|run_skill|capture|bash[[:space:]]+"?[^"[:space:]]*\.sh"?)([[:space:]]+[^|;)&>]*)?/) {
            run = substr($0, RSTART, RLENGTH); sub(/([[:space:]]+2)?[[:space:]]*$/, "", run)
            before = substr($0, 1, RSTART - 1); dirs = ""
            while (match(before, /cd [^;&)]+/)) { dirs = dirs substr(before, RSTART, RLENGTH) "|"; before = substr(before, RSTART + RLENGTH) }
            sub(/.*(\$\(|&&|;|\|)/, "", before)
            key = dirs before run
            if (key in seen) hit(FNR, "same run as line " seen[key] " with no fixture change between: capture once and assert several lines")
            else seen[key] = FNR
        }
        oneline { builder = oneline = 0 }
        END {
            # A `<<` that was no heredoc (a shift, one inside a string) has skipped every line after it.
            if (doc != "") hit(docline, "`<<` opens a heredoc `" doc "` that never closes: the lines after it were not read")
            if (unsectioned) printf "note: %s has %d check%s tagged bit and no section in %s\n", file, unsectioned, unsectioned == 1 ? "" : "s", ledger
        }' "$f" "$f")"
    [[ -n "$found" ]] || continue
    printf '%s\n' "$found"
    hits=$((hits + $(grep -c '^audit: ' <<<"$found")))
done
if ((covered == 0)); then echo "test-style: nothing covered"
elif ((hits == 0)); then echo "test-style: clean"
else echo "test-style: $hits hits"; fi
exit "$unread"
