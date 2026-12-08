#!/usr/bin/env bash
# Writes the /setup answers into the config dir (${CLAUDE_CONFIG_DIR:-$HOME/.claude}) and, for
# PRIVATE, into the clone this script is in. Only the answers given are touched; an unset or empty
# variable leaves its file as it is.
#
#     DESK='<folder>|none' DESK_FETCH='direct|landing' AUTO_UPDATE='on|off' STYLE_FROM='<file>' SETTINGS='<key>=<value> lines' PRIVATE='create' WT_ROOT='<folder>|default' [DRY_RUN=1] bash apply.sh
#
#   DESK         the `desk:` line of rules/research-desk.md (other lines kept); none removes it. The
#                folder must already hold a desk (catalogue/ or rules.md): research-desk/init.sh makes one
#   DESK_FETCH   the browser rule in the desk's own rules.md (DESK, else RD_DESK, else the desk: line):
#                pages direct to the PDF, or landing pages only. Refused when rules.md holds neither
#                line of rules.template.md outside an HTML comment
#   AUTO_UPDATE  creates (on) or removes (off) the marker file auto-update
#   STYLE_FROM   copied to email-style.md; a different previous one is kept as email-style.md.prev
#   SETTINGS     laid over setup-settings.json by settings.py: <key>=<JSON or text>, null for
#                Claude Code's default
#   PRIVATE      create makes <clone>/private with settings.json ({}), traps.md (the trap skill's
#                header, or a copy of the config dir's traps.local.md, which the hooks stop reading
#                once the folder is there), test-notes.md and rules/ (held by an empty .gitkeep).
#                Whatever exists is kept as it is
#   WT_ROOT      the machine's worktree root, the one line of worktrees-root that hooks/lib.sh
#                reads: an absolute or ~/ folder, made where missing and saved only once it is
#                there; default removes the file. Refused: a relative path, one ending in a blank
#                or holding a line break, one that lies under a file
#   DRY_RUN=1    prints what it would write and writes nothing
#
# DESK and DESK_FETCH are taken only where the config dir's skills/research-desk/ exists, and
# STYLE_FROM only where the config dir's skills/email-draft/ exists; elsewhere they are refused.
#
# Every input is checked before any write: a refused one prints `NOT WRITTEN: <why>`, exit 1, nothing
# written. Then, per file: `unchanged: <file>`; or `wrote: <file>` (`would write:` with DRY_RUN)
# followed by the whole new content between `--- begin` and `--- end`; or, when the write fails,
# `NOT WRITTEN: <file>: ...` with the same block for the user to save. The marker prints
# `wrote: <marker> (empty file ...)` or `removed: <marker> ...` (`would ...`, or `NOT WRITTEN:` /
# `NOT REMOVED:`); a folder and worktrees-root's removal print the same lines, a folder's path
# ending in `/`. Exit 1 when any write failed, else 0.
set -uo pipefail
env_soft=1 env_locate=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../hooks/lib.sh
. "$here/../../hooks/lib.sh"
clone="$(cd -P "$here/../.." && pwd -P)"
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
dry="${DRY_RUN:-}" status=0
no() { echo "NOT WRITTEN: $*"; exit 1; }
tmp="$(mktemp -d)" || no "no temporary folder"
trap 'rm -rf "$tmp"' EXIT

desk="${DESK:-}" auto="${AUTO_UPDATE:-}" style="${STYLE_FROM:-}" settings="${SETTINGS:-}"
private="${PRIVATE:-}" wtroot="${WT_ROOT:-}"
[[ -z "$desk${DESK_FETCH:-}" || -d "$here/../research-desk" ]] || no "DESK and DESK_FETCH need the config dir's skills/research-desk/"
[[ -z "$style" || -d "$here/../email-draft" ]] || no "STYLE_FROM needs the config dir's skills/email-draft/"
[[ -z "$private" || "$private" == create ]] || no "PRIVATE is '$private', not create"
if [[ -n "$wtroot" && "$wtroot" != default ]]; then
    [[ "$wtroot" != *[[:space:]] && "$wtroot" != *$'\n'* && "$wtroot" != *$'\r'* ]] || no "WT_ROOT: $(printf '%q' "$wtroot") ends in a blank or holds a line break"
    wtroot="${wtroot%/}"
    [[ "$wtroot" == /?* || "$wtroot" == '~/'?* || "$wtroot" =~ ^[A-Za-z]:[\\/] ]] || no "WT_ROOT: '${WT_ROOT}' is neither an absolute folder nor one under ~/"
    # No pattern substitution: its replacement would read an & in the home folder's name as the match.
    wx="$wtroot"; [[ "$wx" != '~/'* ]] || wx="$HOME/${wx#\~/}"
    # The nearest ancestor that exists decides whether the folder can be made.
    wa="${wx//\\//}"; while [[ ! -e "$wa" && "$wa" == */* ]]; do wa="${wa%/*}"; done
    [[ -d "${wa:-/}" ]] || no "WT_ROOT: $wtroot cannot be made: $wa is a file"
fi
if [[ -n "$desk" && "$desk" != none ]]; then
    x="$desk"; [[ "$x" != '~/'* ]] || x="$HOME/${x#\~/}"
    [[ -d "$x/catalogue" || -f "$x/rules.md" ]] || no "desk: $desk holds no desk (no catalogue/ or rules.md); research-desk/init.sh makes one"
fi
[[ -z "$auto" || "$auto" == on || "$auto" == off ]] || no "AUTO_UPDATE is '$auto', not on or off"
sx="$style"; [[ "$sx" != '~/'* ]] || sx="$HOME/${sx#\~/}"
[[ -z "$style" || -f "$sx" ]] || no "email style: no file $style"
ss="$cfg/setup-settings.json"
if [[ -n "$settings" ]]; then
    PY="$(find_python)" || no "SETTINGS needs Python 3, and none was found"
    r="$(printf '%s\n' "$settings" | "$PY" "$here/settings.py" apply "$ss" "$tmp/settings" | tr -d '\r')" || { printf '%s\n' "$r"; exit 1; }
fi
fetch="${DESK_FETCH:-}"
if [[ -n "$fetch" ]]; then
    # The two lines come from the template init.sh copies, so a desk it made always matches one.
    tpl="$here/../research-desk/rules.template.md" mark='<!-- To open landing pages only'
    direct="$(grep -B1 -F "$mark" "$tpl" 2>/dev/null | head -n 1 | tr -d '\r')"
    landing="$(grep -A1 -F "$mark" "$tpl" 2>/dev/null | tail -n 1 | tr -d '\r')"
    [[ "$direct" == '- '* && "$landing" == '- '* ]] || no "DESK_FETCH: no fetch lines found in $(tool_path "$tpl")"
    case "$fetch" in
        direct) want="$direct" ;;
        landing) want="$landing" ;;
        *) no "DESK_FETCH is '$fetch', not direct or landing" ;;
    esac
    [[ "$desk" != none ]] || no "DESK_FETCH needs a desk, and DESK is none"
    dk="$desk"
    [[ -n "$dk" ]] || dk="${RD_DESK:-}"
    [[ -n "$dk" ]] || dk="$(sed -n 's/^desk: *//p' "$cfg/rules/research-desk.md" 2>/dev/null | head -n 1 | tr -d '\r')"
    [[ -n "$dk" ]] || no "DESK_FETCH: no desk named (DESK, RD_DESK or a desk: line)"
    [[ "$dk" != '~/'* ]] || dk="$HOME/${dk#\~/}"
    dr="$dk/rules.md"
    [[ -f "$dr" ]] || no "DESK_FETCH: no file $(tool_path "$dr")"
    awk -v a="$direct" -v b="$landing" -v w="$want" '
        { l = $0; sub(/\r$/, "", l) }
        /<!--/ { c = 1 }
        !c && (l == a || l == b) { print w (l == $0 ? "" : "\r"); f = 1; next }
        /-->/ { c = 0 }
        { print }
        END { exit !f }' "$dr" > "$tmp/deskrules" ||
        no "DESK_FETCH: $(tool_path "$dr") holds neither fetch line of research-desk/rules.template.md (Fetching); set it there by hand"
fi

show() { echo "--- begin"; cat "$1"; [[ -z "$(tail -c 1 "$1")" ]] || echo; echo "--- end"; }
# put <target> <new content file>
put() {
    local t="$1" n="$2"
    if [[ -f "$t" ]] && cmp -s "$t" "$n"; then echo "unchanged: $(tool_path "$t")"; return; fi
    if [[ -n "$dry" ]]; then echo "would write: $(tool_path "$t")"
    elif mkdir -p "${t%/*}" 2>/dev/null && cp "$n" "$t.new" 2>/dev/null && mv -f "$t.new" "$t" 2>/dev/null; then
        echo "wrote: $(tool_path "$t")"
    else
        rm -f "$t.new" 2>/dev/null
        echo "NOT WRITTEN: $(tool_path "$t"): the write failed; save these lines there yourself"; status=1
    fi
    show "$n"
}
# folder <dir> <note> [gitkeep]: makes <dir> where missing; with gitkeep an empty .gitkeep in it,
# since git tracks no empty folder.
folder() {
    local d="$1" s
    s="$(tool_path "$d" 2>/dev/null)"; s="${s:-$d}"
    if [[ -d "$d" ]]; then echo "unchanged: $s/"
    elif [[ -n "$dry" ]]; then echo "would write: $s/ ($2)"
    elif mkdir -p "$d" 2>/dev/null && { [[ -z "${3:-}" ]] || : 2>/dev/null > "$d/.gitkeep"; }; then echo "wrote: $s/ ($2)"
    else echo "NOT WRITTEN: $s/: make that folder yourself"; status=1; fi
}
# keep <target> <new content file>: put, but a target that exists stays whatever it holds.
keep() { if [[ -e "$1" ]]; then echo "unchanged: $(tool_path "$1")"; else put "$1" "$2"; fi; }

if [[ -n "$desk" ]]; then
    rules="$cfg/rules/research-desk.md" line=""
    [[ "$desk" == none ]] || line="desk: $desk"
    if [[ -f "$rules" ]]; then
        # ENVIRON, not -v: awk -v would read a backslash in the desk's path as an escape sequence.
        DESK_LINE="$line" awk 'BEGIN { line = ENVIRON["DESK_LINE"] }
            /^desk:/ { if (!done && line != "") print line; done = 1; next }
            { print }
            END { if (!done && line != "") print line }' "$rules" > "$tmp/rules"
        put "$rules" "$tmp/rules"
    elif [[ -n "$line" ]]; then
        printf '%s\n' "$line" > "$tmp/rules"; put "$rules" "$tmp/rules"
    else
        echo "unchanged: $(tool_path "$rules") (no such file)"
    fi
fi

if [[ -n "$style" ]]; then
    st="$cfg/email-style.md"
    cp "$sx" "$tmp/style"
    if [[ -z "$dry" && -f "$st" ]] && ! cmp -s "$st" "$tmp/style"; then
        cp "$st" "$st.prev" && echo "kept the previous one as $(tool_path "$st.prev")"
    fi
    put "$st" "$tmp/style"
fi

mk="$cfg/auto-update"
if [[ "$auto" == on ]]; then
    if [[ -e "$mk" ]]; then echo "unchanged: $(tool_path "$mk")"
    elif [[ -n "$dry" ]]; then echo "would write: $(tool_path "$mk") (empty file: automatic updates on)"
    elif mkdir -p "$cfg" 2>/dev/null && : 2>/dev/null > "$mk"; then echo "wrote: $(tool_path "$mk") (empty file: automatic updates on)"
    else echo "NOT WRITTEN: $(tool_path "$mk"): create that empty file yourself"; status=1; fi
elif [[ "$auto" == off ]]; then
    if [[ ! -e "$mk" ]]; then echo "unchanged: $(tool_path "$mk") (no such file)"
    elif [[ -n "$dry" ]]; then echo "would remove: $(tool_path "$mk") (automatic updates off)"
    elif rm -f "$mk" 2>/dev/null && [[ ! -e "$mk" ]]; then echo "removed: $(tool_path "$mk") (automatic updates off)"
    else echo "NOT REMOVED: $(tool_path "$mk"): delete that file yourself"; status=1; fi
fi

[[ -z "$fetch" ]] || put "$dr" "$tmp/deskrules"
[[ -z "$settings" ]] || put "$ss" "$tmp/settings"

if [[ "$private" == create ]]; then
    pd="$clone/private" old="$cfg/traps.local.md" moved=""
    # shellcheck source=../trap/labels.sh
    . "$here/../trap/labels.sh"
    printf '{}\n' > "$tmp/p-settings"
    printf '# Test notes\n\nThe incident behind each test check tagged bit: a "## " heading with the path of each test file, under it a "### " heading with the name of each check, under that the incidents, one per line.\n' > "$tmp/p-notes"
    if [[ -f "$old" && ! -e "$pd/traps.md" ]]; then cp "$old" "$tmp/p-traps"; moved=1; else private_file "$tmp/p-traps"; fi
    keep "$pd/settings.json" "$tmp/p-settings"
    keep "$pd/traps.md" "$tmp/p-traps"
    [[ -z "$moved" ]] || echo "note: private/traps.md is a copy of $(tool_path "$old"), which is no longer read now that the clone has a private/ folder"
    keep "$pd/test-notes.md" "$tmp/p-notes"
    folder "$pd/rules" "empty folder, held by .gitkeep: your own rule files" gitkeep
fi

if [[ -n "$wtroot" ]]; then
    wf="$cfg/worktrees-root"
    if [[ "$wtroot" == default ]]; then
        if [[ ! -e "$wf" ]]; then echo "unchanged: $(tool_path "$wf") (no such file)"
        elif [[ -n "$dry" ]]; then echo "would remove: $(tool_path "$wf") (worktrees go beside each checkout)"
        elif rm -f "$wf" 2>/dev/null && [[ ! -e "$wf" ]]; then echo "removed: $(tool_path "$wf") (worktrees go beside each checkout)"
        else echo "NOT REMOVED: $(tool_path "$wf"): delete that file yourself"; status=1; fi
    else
        # The folder first: a root saved without its folder would send every worktree script there.
        printf '%s\n' "$wtroot" > "$tmp/wtroot"
        folder "$wx" "the worktree root: one folder per project goes under it"
        if [[ -d "$wx" || -n "$dry" ]]; then put "$wf" "$tmp/wtroot"
        else echo "NOT WRITTEN: $(tool_path "$wf"): its folder was not made, so the root is not saved"; status=1; fi
    fi
fi
exit "$status"
