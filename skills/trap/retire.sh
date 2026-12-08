#!/usr/bin/env bash
# Moves a project trap to work/traps_retired.md, or removes it where that file does not exist. Used by /trap retire.
#
#     TITLE='...' BIT_WHEN='...' WHAT='...' FIXED_BY='...' SLUG='...' bash retire.sh
#     SCOPE=global TITLE='...' bash retire.sh
#
# TITLE is the entry's exact heading text. The retired entry follows the template at the top of
# traps_retired.md (a middle dot or em dash in its stamp is written as ` - `); without a template
# the entry moves as written and gains a `Fixed by:` line. The retired copy is written before the
# entry leaves traps.md, into a traps_retired.md made first where there is none. Prints `retired to
# <path>` (with ` (created)` for a new file) and the docs repo's `git diff --stat -- work/`, or
# `no entry headed '### <title>' in <path>`, in which case nothing changes; exits 0. `NOT RETIRED:
# <why>` (exit 1) when a write fails, naming what it left changed.
# With SCOPE=global it removes the entry from whichever global file holds it, the public traps.md
# first, then the private file; global traps keep no retired file. It prints `removed from <path>
# (global traps keep no retired file)` and that repo's diffstat, or `no global traps file` or `no
# entry headed '### <title>' in <public> or <private>`, in which case nothing changes.
set -uo pipefail
: "${TITLE:?TITLE is required}"
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
d="$(date +%F)"
if [[ "${SCOPE:-project}" == global ]]; then
    # lib_path comes from env-lib.sh, which shellcheck does not follow here.
    # shellcheck source=../../hooks/lib.sh disable=SC2154
    . "$lib_path"
    if ! global_traps_scan || ((${#GT_FILES[@]} == 0)); then echo "no global traps file"; exit 0; fi
    f=""; r=''
    for i in "${!GT_TITLE[@]}"; do [[ "${GT_TITLE[i]}" == "### $TITLE" ]] && { f="${GT_FILE[i]}"; break; }; done
    [[ -n "$f" ]] || { echo "no entry headed '### $TITLE' in $(tool_path "${GT_FILES[0]}")${GT_FILES[1]:+ or $(tool_path "${GT_FILES[1]}")}"; exit 0; }
else
    : "${BIT_WHEN:?BIT_WHEN is required}" "${WHAT:?WHAT is required}" "${FIXED_BY:?FIXED_BY is required}" "${SLUG:?SLUG is required}"
    env_guard trap
    [[ -n "$CLAUDE_DIR" ]] || { echo "no .claude directory found from $PWD"; exit 1; }
    f="$CLAUDE_DIR/work/traps.md"; r="$CLAUDE_DIR/work/traps_retired.md"
    author="${OWNER_NAME:-$(git -C "$CLAUDE_DIR" config user.name)}"; author="${author%% *}"
fi
# ENVIRON, not -v: awk -v would turn a backslash in the title into an escape sequence. The entry
# ends at the next heading of level 1 to 3, tested by length: not every awk reads #{1,3}.
block="$(tr -d '\r' <"$f" | H="### $TITLE" awk '$(0) == ENVIRON["H"] { on = 1; print; next } on && match($(0), /^#+ /) && RLENGTH <= 4 { exit } on { print }')"
# Only the first entry of that title goes, the one copied; trailing blank lines go as in promote.sh.
remove() {
    local eol=''; [[ -z "$(head -c 4096 "$f" | tr -dc '\r')" ]] || eol=$'\r'   # Git Bash's awk drops CRs; put them back
    tr -d '\r' <"$f" | H="### $TITLE" awk '!done && $(0) == ENVIRON["H"] { skip = done = 1; next } skip && match($(0), /^#+ /) && RLENGTH <= 4 { skip = 0 } !skip' |
        sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' |
        while IFS= read -r line; do printf '%s%s\n' "$line" "$eol"; done >"$f.tmp" && mv "$f.tmp" "$f"
}
if [[ -z "$block" ]]; then echo "no entry headed '### $TITLE' in $(tool_path "$f")"; else
    if [[ -z "$r" ]]; then
        remove || { echo "NOT RETIRED: $(tool_path "$f") could not be rewritten"; exit 1; }
        echo "removed from $(tool_path "$f") (global traps keep no retired file)"
        git -C "$(dirname "$f")" diff --stat -- "$(basename "$f")" 2>/dev/null
        exit 0
    fi
    # The copy is written first: removing first would lose the entry if the write then failed.
    if [[ ! -f "$r" ]]; then
        printf '# Retired traps\n\nTraps that stopped biting, each with the change that fixed it: reverting that change brings the trap back.\n' >"$r" ||
            { echo "NOT RETIRED: $(tool_path "$r") could not be created; nothing changed"; exit 1; }
        made=" (created)"
    fi
    {
        reol=''; [[ -z "$(head -c 4096 "$r" | tr -dc '\r')" ]] || reol=$'\r'
        rtpl="$(tr -d '\r' <"$r" | awk '!on && /^### </ { on = 1 } on && /^(## |### [^<])/ { exit } on')"
        if [[ -n "$rtpl" ]]; then
            out="$(T="$TITLE" B="$BIT_WHEN" W="$WHAT" X="$FIXED_BY" D="$d" A="$author" G="$SLUG" LC_ALL=C awk '
                function fill(v) { match($(0), /^- (\*\*[^*]+:\*\*|[^:]+:)/); return substr($(0), 1, RLENGTH) " " v }
                /^### </ { print "### " ENVIRON["T"]; next }
                /^- / && tolower($(0)) ~ /bit(es)? when/ { print fill(ENVIRON["B"]); next }
                /^- / && tolower($(0)) ~ /what happened/ { print fill(ENVIRON["W"]); next }
                /^- / && tolower($(0)) ~ /fixed by/ { print fill(ENVIRON["X"]); next }
                /^\*/ { gsub(/ [^ -~]+ /, " - "); gsub(/<YYYY-MM-DD>/, ENVIRON["D"]); gsub(/<author>/, ENVIRON["A"]); gsub(/<slug>/, ENVIRON["G"]) }
                { print }' <<<"$rtpl")"
        else
            lbl='- Fixed by:'; grep -q '^- \*\*' <<<"$block" && lbl='- **Fixed by:**'
            out="$(sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' <<<"$block")"$'\n'"$lbl $FIXED_BY; retired $d - $author."
        fi
        { [[ -z "$(tail -c1 "$r")" ]] || printf '%s\n' "$reol"
          [[ -z "$(tail -n1 "$r" | tr -d '\r')" ]] || printf '%s\n' "$reol"
          while IFS= read -r line; do printf '%s%s\n' "$line" "$reol"; done <<<"$out"; } >>"$r"
    } || { echo "NOT RETIRED: the entry could not be written to $(tool_path "$r"); $(tool_path "$f") is unchanged"; exit 1; }
    remove || { echo "NOT RETIRED: written to $(tool_path "$r") but $(tool_path "$f") could not be rewritten: remove the entry there by hand"; exit 1; }
    echo "retired to $r${made:-}"
    git -C "$CLAUDE_DIR" diff --stat -- work/ 2>/dev/null
    exit 0
fi
