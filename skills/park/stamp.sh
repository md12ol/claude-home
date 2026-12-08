#!/usr/bin/env bash
# Stamps $WORK_CURRENT/handoff.md for /park; move.sh calls it. With BLOCKED and SLUG set, writes
# the line `**Blocked on:** <BLOCKED>. Resume with \`/load <SLUG>\`.` right under the heading, or
# under a `**Machine:**` line in the first three lines (replacing any earlier Blocked on:
# paragraph, bold or plain), keeping the file's line ending, and prints it. Always turns the first
# `**Machine:**` line's ` saved <YYYY-MM-DD HH:MM> ` into ` parked <now> ` (the MACHINES=multi
# stamp; a file without one is left alone), so no session types the time. Without BLOCKED it prints
# nothing.
#
#     SLUG=<slug> BLOCKED="<the event that unblocks it>" bash stamp.sh      # from the project
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
[[ -n "${WORK_CURRENT:-}" ]] || { echo "STOP: no task directory here; run step 0 and do what it says"; exit 1; }
h="$CLAUDE_DIR/$WORK_CURRENT/handoff.md"
[[ -f "$h" ]] || { echo "NO HANDOFF: $(tool_path "$h")"; exit 1; }
if [[ -n "${BLOCKED:-}" ]]; then
    [[ -n "${SLUG:-}" ]] || { echo "usage: SLUG=<slug> BLOCKED=\"<event>\" bash stamp.sh" >&2; exit 2; }
    line="**Blocked on:** ${BLOCKED%.}. Resume with \`/load $SLUG\`."
    eol=$'\n'; [[ $(tr -cd '\r' < "$h" | wc -c) -gt 0 ]] && eol=$'\r\n'
    tmp="$(mktemp)"
    # The line comes through the environment, since awk -v eats backslashes. The result goes back
    # through cat: a mv would give the handoff the temp file's owner-only mode and replace a
    # symlink.
    PARK_LINE="$line" awk -v eol="$eol" '
        BEGIN { line = ENVIRON["PARK_LINE"] }
        { sub(/\r$/, ""); L[NR] = $0 }
        END {
            ins = 1
            for (i = 2; i <= 3 && i <= NR; i++) if (L[i] ~ /^\*\*Machine:\*\*/) ins = i
            # An earlier paragraph goes whole, bold or plain, wrapped lines too: it ends where
            # blocked_on in planlib.sh stops reading one.
            for (i = 1; i <= NR; i++) {
                if (L[i] ~ /^(\*\*)?Blocked on:/) old = 1
                else if (old && (L[i] == "" || L[i] ~ /^(\*\*|#|- )/)) old = 0
                skip[i] = old
            }
            for (i = 1; i <= NR; i++) {
                # The blank after a removed paragraph goes too when the line before it was blank.
                if (!skip[i] && !(L[i] == "" && blank && skip[i - 1])) { printf "%s%s", L[i], eol; blank = (L[i] == "") }
                if (i == ins) {
                    printf "%s%s", line, eol; blank = 0
                    j = i + 1; while (j <= NR && skip[j]) j++
                    if (j <= NR && L[j] !~ /^[[:space:]]*$/) { printf "%s", eol; blank = 1 }
                }
            }
            if (NR < 1) printf "%s%s", line, eol
        }' "$h" > "$tmp" && cat "$tmp" > "$h" ||
        { rm -f "$tmp"; echo "STAMP FAILED: the Blocked on line of $(tool_path "$h") was not written"; exit 1; }
    rm -f "$tmp"
    echo "$line"
fi
now="$(date '+%Y-%m-%d %H:%M')"
# awk keeps each line's own ending, where `sed -i` on Git Bash would turn CRLF to LF.
tmp="$(mktemp)" || { echo "STAMP FAILED: no temp file for the Machine line"; exit 1; }
eol=$'\n'; [[ $(tr -cd '\r' < "$h" | wc -c) -gt 0 ]] && eol=$'\r\n'
awk -v now="$now" -v eol="$eol" '
    { sub(/\r$/, "") }
    !m && /^\*\*Machine:\*\*/ {
        m = 1
        if (!sub(/ (saved|parked) [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9] /, " parked " now " ")) sub(/ saved /, " parked ")
    }
    { printf "%s%s", $0, eol }' "$h" > "$tmp" && cat "$tmp" > "$h" ||
    { rm -f "$tmp"; echo "STAMP FAILED: the Machine line of $(tool_path "$h") was not rewritten"; exit 1; }
rm -f "$tmp"
exit 0
