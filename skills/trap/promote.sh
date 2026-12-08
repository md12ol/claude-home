#!/usr/bin/env bash
# Moves a project trap to the private global traps file in the global format. Used by /trap promote.
#
#     TITLE='...' APPLIES='all' bash promote.sh
#
# TITLE is the entry's exact heading text; APPLIES is `all` or a subset of `windows linux macos`.
# The entry gets plain labels, `- Applies:` after the heading and an `- Added: <date> - from
# <project>` line, and is appended to the private file (GLOBAL_TRAPS_PRIVATE, made with its header
# when missing) in its line ending; the project's name never reaches the public traps.md. Prints
# `promoted: <title>`, then `moved to <global path>` (the project entry is removed, with no blank line
# left at the end of the file) or, where PEOPLE=shared, `copied to <global path>
# (PEOPLE=shared: the project entry stays)`, then the docs repo's `git diff --stat`, the private
# file's too where git tracks its folder, and append.sh's `global:` line. Otherwise one line
# and no change: `no global traps file here: nothing to promote to`, `no entry headed '### <title>'
# in <path>`, `already in <global path>: ...` for a title either global file has, or the non-ASCII
# separator refusal followed by `  <file>:<line>: <text>` for each line that holds one. When the
# project file cannot be rewritten after the copy: `NOT MOVED: in both files; ...`. Exits 0, but 1
# after resolve.sh's guard lines or for an APPLIES that is not `all` or words from `windows linux macos`.
set -uo pipefail
: "${TITLE:?TITLE is required}"
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
env_guard trap
# shellcheck source=labels.sh
. "$(dirname "${BASH_SOURCE[0]}")/labels.sh"
[[ -n "$CLAUDE_DIR" ]] || { echo "no .claude directory found from $PWD"; exit 1; }
[[ "${APPLIES:-all}" =~ ^(all|(windows|linux|macos)( (windows|linux|macos))*)$ ]] ||
    { echo "APPLIES '${APPLIES}' is neither all nor words from windows linux macos: nothing promoted"; exit 1; }
f="$CLAUDE_DIR/work/traps.md"; g="${GLOBAL_TRAPS_PRIVATE:-}"; d="$(date +%F)"
# ENVIRON, not -v: awk -v would turn a backslash in the title into an escape sequence. The entry
# ends at the next heading of level 1 to 3, tested by length: not every awk reads #{1,3}.
block="$(tr -d '\r' <"$f" | H="### $TITLE" awk '$(0) == ENVIRON["H"] { on = 1; print; next } on && match($(0), /^#+ /) && RLENGTH <= 4 { exit } on { print }')"
held=""
if [[ -n "$g" ]]; then
    # lib_path comes from env-lib.sh, which shellcheck does not follow here.
    # shellcheck source=../../hooks/lib.sh disable=SC2154
    . "$lib_path"
    global_traps_scan
    for i in "${!GT_TITLE[@]}"; do [[ "${GT_TITLE[i]}" == "### $TITLE" ]] && { held="${GT_FILE[i]}"; break; }; done
fi
if [[ -z "$g" ]]; then echo "no global traps file here: nothing to promote to"
elif [[ -z "$block" ]]; then echo "no entry headed '### $TITLE' in $(tool_path "$f")"
elif [[ -n "$held" ]]; then
    echo "already in $(tool_path "$held"): '### $TITLE'; nothing promoted (retire one, or retitle the project entry)"
else
    out="$(sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' <<<"$block" | awk -v a="- Applies: ${APPLIES:-all}" -v added="- Added: $d - from ${PROJECT_NAME:-$(basename "$PROJECT_DIR")}" '
        function relabel(l) { sub(/^- (\*\*)?[^:]*:(\*\*)?/, l); print }
        NR == 1 { print; print a; next }
        /^- / && tolower($(0)) ~ /^- (\*\*)?bites? when/ { relabel("- Bites when:"); next }
        /^- / && tolower($(0)) ~ /^- (\*\*)?(do this )?instead/ { relabel("- Instead:"); next }
        /^- / && tolower($(0)) ~ /^- (\*\*)?why/ { relabel("- Why:"); next }
        /^- / && tolower($(0)) ~ /^- (\*\*)?added/ { print added; seen = 1; next }
        { print }
        END { if (!seen) print added }')"
    # The em dash and middle dot, assembled at run time: the pre-commit refuses them spelled in a source.
    b='\'; seps="$(printf '%b' "${b}0342${b}0200${b}0224|${b}0302${b}0267")"
    if sed 's/`[^`]*`//g' <<<"$out" | LC_ALL=C grep -qE " [^ -~]+ |$seps"; then
        echo "non-ASCII separator outside a code span (an em dash, a middle dot, or any non-ASCII run with a space on each side): rewrite that sentence in the project entry with the Edit tool, never sed -i, which turns a CRLF file into LF (comma, colon or two sentences), then run promote.sh again once"
        # Every offending line, so one rewrite clears them all before the single retry.
        start="$(tr -d '\r' <"$f" | grep -nxF -- "### $TITLE" | head -n1 | cut -d: -f1)"
        i=0
        while IFS= read -r line; do
            sed 's/`[^`]*`//g' <<<"$line" | LC_ALL=C grep -qE " [^ -~]+ |$seps" && echo "  $(tool_path "$f"):$((start + i)): $line"
            i=$((i + 1))
        done <<<"$block"
    elif ! private_file "$g"; then echo "nothing promoted: $(tool_path "$g") cannot be created"
    else
        geol=''; [[ -z "$(head -c 4096 "$g" | tr -dc '\r')" ]] || geol=$'\r'
        [[ -z "$(tail -c1 "$g")" ]] || printf '%s\n' "$geol" >>"$g"
        [[ -z "$(tail -n1 "$g" | tr -d '\r')" ]] || printf '%s\n' "$geol" >>"$g"
        while IFS= read -r line; do printf '%s%s\n' "$line" "$geol"; done <<<"$out" >>"$g"
        if [[ "${PEOPLE:-solo}" == shared ]]; then echo "promoted: $TITLE"; echo "copied to $g (PEOPLE=shared: the project entry stays)"; else
            eol=''; [[ -z "$(head -c 4096 "$f" | tr -dc '\r')" ]] || eol=$'\r'   # Git Bash's awk drops CRs; put them back
            # The blank line that separated the last entry from the one above it goes with it.
            # Only the first entry of that title goes, the one copied above.
            if tr -d '\r' <"$f" | H="### $TITLE" awk '!done && $(0) == ENVIRON["H"] { skip = done = 1; next } skip && match($(0), /^#+ /) && RLENGTH <= 4 { skip = 0 } !skip' |
                sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' |
                while IFS= read -r line; do printf '%s%s\n' "$line" "$eol"; done >"$f.tmp" && mv "$f.tmp" "$f"; then
                echo "promoted: $TITLE"; echo "moved to $g"
            else
                rm -f "$f.tmp"; echo "promoted: $TITLE"; echo "NOT MOVED: in both files; $(tool_path "$f") could not be rewritten, so remove the entry there with the Edit tool"
            fi
        fi
        git -C "$CLAUDE_DIR" diff --stat -- work/ 2>/dev/null
        ! private_tracked "$g" || git -C "${g%/*}" diff --stat -- traps.md
        global_note "$g"
    fi
fi
