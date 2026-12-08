#!/usr/bin/env bash
# Appends one decision to work/decisions.md in the file's own shape and line ending. Used by /decide.
#
#     TITLE='...' CHOSE='...' WHY='...' REJECTED='...' AFFECTS='...' SUPERSEDES='' SLUG='...' bash append.sh
#
# Creates a missing file with the default template. The shape comes from the file: the timed heading
# `## <date> <HH:MM> - <author> - <title>` when the template or the newest entry has it (always where
# PEOPLE=shared), and the newest entry's closing `*...*` stamp, rewritten with today's date, the
# author and SLUG. SUPERSEDES may be empty; the line is written only when it is not.
# Prints `note: the template at the top of <path> is stale; following the newest entry` when the
# template's heading shape differs from the newest entry's, or `note: timed heading, since
# PEOPLE=shared` when that alone times it. On success prints `git diff --numstat`
# for the file; where git has no diff to show (not a git repo, or the file not tracked yet), one
# line saying so. Runs resolve.sh's guard first: its `NO ENV` or `STOP` lines, exit 1. An entry of
# any shape with an em dash, middle dot or other spaced non-ASCII run outside a code span is refused
# before anything is written or created: the one line printed starts `non-ASCII separator`, exit 1.
# Exits 0, except: when a line of the staged file changed or went, it writes nothing, prints
# `deletions in work/decisions.md: a past entry changed, ...`, each such line as `  <n>: <text>`
# (the first 20) and the line saying to stop, and exits 1; when the work/ directory is missing or
# the file cannot be created or written, the one line is `NOT APPENDED: <why>`, nothing is created,
# and it exits 1.
set -uo pipefail
: "${TITLE:?TITLE is required}" "${CHOSE:?CHOSE is required}" "${WHY:?WHY is required}" "${REJECTED:?REJECTED is required}" "${AFFECTS:?AFFECTS is required}" "${SLUG:?SLUG is required}"
SUPERSEDES="${SUPERSEDES:-}"
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
env_guard decide
[[ -n "$CLAUDE_DIR" ]] || { echo "NOT APPENDED: no .claude directory found from $PWD"; exit 1; }
f="$CLAUDE_DIR/work/decisions.md"
[[ -d "${f%/*}" ]] || { echo "NOT APPENDED: $(tool_path "${f%/*}") does not exist"; exit 1; }
template='# Decisions\n\nAppend-only, newest at the bottom. Never edit a past entry: write a new one that supersedes it.\n\n## <YYYY-MM-DD> - <short title>\n**Chose:**\n**Why:**\n**Rejected:**\n**Affects:**\n**Supersedes:** <earlier entry, if any>\n'
eol=''
if [[ -e "$f" ]]; then
    # Opening for append writes nothing, so a refused open leaves the file as it was.
    { : >>"$f"; } 2>/dev/null || { echo "NOT APPENDED: $(tool_path "$f") cannot be written"; exit 1; }
    body="$(tr -d '\r' <"$f")"                 # Windows checkouts carry CRLF
    [[ -z "$(head -c 4096 "$f" | tr -dc '\r')" ]] || eol=$'\r'   # append in the file's own line ending
else
    body="$(printf "$template")"
fi
# Pipes, not `< <(...)`, which under Git Bash can read another process's data; the file can pass the
# 64 KiB at which a here-string hangs. sed, not grep -m1, reads to the end, so printf never meets a
# closed pipe.
tpl="$(printf '%s\n' "$body" | grep -E '^## <' | sed -n 1p)"
new="$(printf '%s\n' "$body" | grep -E '^## [0-9]{4}-[0-9]{2}-[0-9]{2} ' | grep -v 'Task complete' | tail -n1)"
timed=no
[[ "$tpl" == *'<HH:MM>'* || "$new" =~ ^##\ [0-9-]{10}\ [0-9]{2}:[0-9]{2}\ -\  ]] && timed=yes
# A union merge needs author and time in each heading.
[[ "${PEOPLE:-solo}" == shared && "$timed" == no ]] && { timed=yes; echo "note: timed heading, since PEOPLE=shared"; }
stamp="$(printf '%s\n' "$body" | DEC_HEAD="$new" awk 'BEGIN { h = ENVIRON["DEC_HEAD"] } $(0) == h { on = 1; s = ""; next } on && /^## / { on = 0 } on && /^\*[^*].*\*$/ { s = $(0) } END { print s }')"
author="${OWNER_NAME:-$(git -C "$CLAUDE_DIR" config user.name)}"; author="${author%% *}"
[[ -n "$stamp" || "${PEOPLE:-solo}" != shared ]] || stamp="*Decision logged $(date '+%F %H:%M') - $author.*"
[[ -n "$tpl" && "$new" =~ ^##\ [0-9-]{10}\ [0-9]{2}:[0-9]{2}\ -\  && "$tpl" != *'<HH:MM>'* ]] && echo "note: the template at the top of $(tool_path "$f") is stale; following the newest entry"

d="$(date +%F)"; t="$(date +%H:%M)"
entry="$(
    if [[ "$timed" == yes ]]; then echo "## $d $t - $author - $TITLE"; else echo "## $d - $TITLE"; fi
    echo "**Chose:** $CHOSE"; echo "**Why:** $WHY"; echo "**Rejected:** $REJECTED"; echo "**Affects:** $AFFECTS"
    [[ -z "$SUPERSEDES" ]] || echo "**Supersedes:** $SUPERSEDES"
    if [[ -n "$stamp" ]]; then
        echo; LC_ALL=C sed -E "s/ [^ -~]+ / - /g; s/[0-9]{4}-[0-9]{2}-[0-9]{2}( [0-9]{2}:[0-9]{2})?/$d $t/; s/ - [^-]+\.\*\$/ - $author.*/; s/^\*[^ ]+ - /*$SLUG - /" <<<"$stamp"
    fi
)"
# The em dash and middle dot, assembled at run time: the pre-commit refuses them spelled in a source.
b='\'; seps="$(printf '%b' "${b}0342${b}0200${b}0224|${b}0302${b}0267")"
if sed 's/`[^`]*`//g' <<<"$entry" | LC_ALL=C grep -qE " [^ -~]+ |$seps"; then
    echo "non-ASCII separator in the entry (an em dash, a middle dot, or any non-ASCII run with a space on each side, such as an arrow): rewrite that sentence (comma, colon, parentheses or two sentences)"
    exit 1
fi
[[ -e "$f" ]] || printf "$template" 2>/dev/null >"$f" || { echo "NOT APPENDED: $(tool_path "$f") cannot be created"; exit 1; }
tracked=no
git -C "$CLAUDE_DIR" rev-parse --git-dir >/dev/null 2>&1 && git -C "$CLAUDE_DIR" ls-files --error-unmatch -- work/decisions.md >/dev/null 2>&1 && tracked=yes
# The staged file must be a prefix of this one: numstat alone can pair a deleted line with an
# identical line of the new entry and report 0 deletions. Restoring the file would also drop every
# entry appended since the last save, so the lines are named and the user decides. `:./` because a
# bare `:path` is read from the repo's root, which is above .claude/ where the code repo tracks it.
if [[ $tracked == yes && "$body" != "$(git -C "$CLAUDE_DIR" show :./work/decisions.md 2>/dev/null | tr -d '\r')"* ]]; then
    echo "deletions in work/decisions.md: a past entry changed, so nothing was appended; these lines of the staged file changed or went:"
    git -C "$CLAUDE_DIR" diff --ignore-cr-at-eol -U0 -- work/decisions.md | tr -d '\r' |
        awk '/^@@/ { split($2, a, ","); n = substr(a[1], 2) + 0; next } /^-/ && !/^---/ { print "  " n ": " substr($0, 2); n++ }' | head -n 20
    echo "Report these lines to the user and stop: never restore, rewrite or commit the file yourself."
    exit 1
fi
# A file without a final newline gets one first, which git counts as one line deleted and re-added.
nonl=0; [[ -z "$(tail -c1 "$f")" ]] || nonl=1
blank=0; [[ -z "$(tail -n1 "$f" | tr -d '\r')" ]] || blank=1
{
    ((nonl == 0)) || printf '%s\n' "$eol"
    ((blank == 0)) || printf '%s\n' "$eol"
    while IFS= read -r line; do printf '%s%s\n' "$line" "$eol"; done <<<"$entry"
} 2>/dev/null >>"$f" || { echo "NOT APPENDED: the write to $(tool_path "$f") failed"; exit 1; }
if ! git -C "$CLAUDE_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    echo "appended to $(tool_path "$f"); $(tool_path "$CLAUDE_DIR") is not a git repo, so there is no diff to check"
elif [[ $tracked == no ]]; then
    echo "appended to $(tool_path "$f"); the file is not tracked by git yet, so there is no diff to check"
else
    ns="$(git -C "$CLAUDE_DIR" diff --numstat -- work/decisions.md)"
    echo "$ns"
    if ((nonl)) && [[ "$(cut -f2 <<<"$ns")" == 1 ]]; then
        echo "the one deletion is the last line gaining its final newline; no past entry changed"
    fi
fi
exit 0
