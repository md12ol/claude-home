#!/usr/bin/env bash
# Appends one trap entry in the file's own format and line ending. Used by /trap after shape.sh.
#
#     SCOPE=project|global TITLE='...' BITES='...' INSTEAD='...' WHY='...' SLUG='...' [APPLIES='all'] bash append.sh
#
# Resolves the file and labels exactly as shape.sh does (SCOPE defaults to project; a global scope
# with no config repo falls back to the project file). A global entry goes to the private traps file
# (GLOBAL_TRAPS_PRIVATE), which is created with its header when missing; APPLIES is written only
# there. Prints nothing on success, except after a global write the line `global: <path> on branch
# <b>, uncommitted; the commit is the user's (/save never commits it)` for a private/traps.md in a
# folder git tracks, or `global: <path>, not tracked; nothing to commit` for any other. An entry with an em dash, a
# middle dot or another spaced non-ASCII run outside a code span is refused and not written: the
# line printed starts `non-ASCII separator outside a code span`, followed by `  <FIELD>: <value>`
# for each field that holds one. Exits 0, except when WHY has no `Reproduced ` or `Not
# reproduced:` mark, APPLIES is not `all` or words from `windows linux macos`, or the file's
# directory is missing or the file cannot be created or written: then the one line is `NOT
# APPENDED: <why>`, nothing is created, and it exits 1.
set -uo pipefail
: "${TITLE:?TITLE is required}" "${BITES:?BITES is required}" "${INSTEAD:?INSTEAD is required}" "${WHY:?WHY is required}" "${SLUG:?SLUG is required}"
# shellcheck source=labels.sh
. "$(dirname "${BASH_SOURCE[0]}")/labels.sh"
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ "$WHY" == *"Reproduced "* || "$WHY" == *"Not reproduced:"* ]] ||
    { echo "NOT APPENDED: WHY holds neither \`Reproduced <YYYY-MM-DD>: ...\` nor \`Not reproduced: <why>\`; add the mark and run it again"; exit 1; }
[[ "${APPLIES:-all}" =~ ^(all|(windows|linux|macos)( (windows|linux|macos))*)$ ]] ||
    { echo "NOT APPENDED: APPLIES '${APPLIES}' is neither all nor words from windows linux macos"; exit 1; }
scope="${SCOPE:-project}"
[[ "$scope" == global && -z "${GLOBAL_TRAPS_PRIVATE:-}" ]] && scope=project
if [[ "$scope" == global ]]; then f="$GLOBAL_TRAPS_PRIVATE"; else
    [[ -n "$CLAUDE_DIR" ]] || { echo "NOT APPENDED: no .claude directory found from $PWD"; exit 1; }
    f="$CLAUDE_DIR/work/traps.md"
fi
[[ -d "${f%/*}" ]] || { echo "NOT APPENDED: $(tool_path "${f%/*}") does not exist"; exit 1; }
# A missing private file is made only once the entry passes the checks below: a tracked one would
# otherwise appear in the clone holding no entry.
if [[ "$scope" == project ]]; then
    [[ -e "$f" ]] || printf '# Traps\n\n### <the mistake it prevents>\n- Bites when:\n- Instead:\n- Why:\n- Added: <YYYY-MM-DD>\n' 2>/dev/null >"$f" || { echo "NOT APPENDED: $(tool_path "$f") cannot be created"; exit 1; }
fi
# Opening for append writes nothing, so a refused open leaves the file as it was.
[[ ! -e "$f" ]] || { : >>"$f"; } 2>/dev/null || { echo "NOT APPENDED: $(tool_path "$f") cannot be written"; exit 1; }
eol=''; [[ ! -e "$f" || -z "$(head -c 4096 "$f" | tr -dc '\r')" ]] || eol=$'\r'   # append in the file's own line ending
if [[ -e "$f" ]]; then entry_labels "$f" "$scope"; else entry_labels /dev/null "$scope"; fi

d="$(date +%F)"
entry="$(
    echo "### $TITLE"
    [[ "$scope" == global ]] && echo "- Applies: ${APPLIES:-all}"
    echo "$L_BITES $BITES"; echo "$L_INSTEAD $INSTEAD"; echo "$L_WHY $WHY"
    if [[ "$L_SLUG" == yes ]]; then echo "$L_ADDED $d - $SLUG"; else echo "$L_ADDED $d"; fi
)"
# The em dash and middle dot, assembled at run time: the pre-commit refuses them spelled in a source.
b='\'; seps="$(printf '%b' "${b}0342${b}0200${b}0224|${b}0302${b}0267")"
dashed() { sed 's/`[^`]*`//g' <<<"$1" | LC_ALL=C grep -qE " [^ -~]+ |$seps"; }
if dashed "$entry"; then
    echo "non-ASCII separator outside a code span (an em dash, a middle dot, or any non-ASCII run with a space on each side, such as an arrow): rewrite that sentence (comma, colon, parentheses or two sentences), then run append.sh again once"
    for v in TITLE BITES INSTEAD WHY; do dashed "${!v}" && echo "  $v: ${!v}"; done
    exit 0
fi
[[ -e "$f" ]] || private_file "$f" || { echo "NOT APPENDED: $(tool_path "$f") cannot be created"; exit 1; }
nonl=0; [[ -z "$(tail -c1 "$f")" ]] || nonl=1
blank=0; [[ -z "$(tail -n1 "$f" | tr -d '\r')" ]] || blank=1
{
    ((nonl == 0)) || printf '%s\n' "$eol"
    ((blank == 0)) || printf '%s\n' "$eol"
    while IFS= read -r line; do printf '%s%s\n' "$line" "$eol"; done <<<"$entry"
} 2>/dev/null >>"$f" || { echo "NOT APPENDED: the write to $(tool_path "$f") failed"; exit 1; }
[[ "$scope" != global ]] || global_note "$f"
exit 0
