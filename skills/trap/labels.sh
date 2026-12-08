#!/usr/bin/env bash
# Sourced by the trap scripts: the labels a traps file's entries use, so shape.sh and append.sh
# agree; the private traps file's header; the line a global write prints.
#
#     . labels.sh; entry_labels <file> <project|global>
#     private_file <path>    # creates the private traps file with its header where missing; 1 if it cannot
#     private_tracked <path> # 0 where the private traps file is one git tracks the folder of
#     global_note <path>     # the `global:` line after a write to a global traps file
#
# Sets L_BITES, L_INSTEAD, L_WHY and L_ADDED to the labels exactly as the template at the top of the
# file writes them (`### <...>` and the lines under it; without one, the first entry), and L_SLUG to
# yes where Added: carries a slug (the template asks for one, or PEOPLE=shared). A label the file
# gives nowhere is the plain one. The global file has fixed plain labels and always a slug. Bash
# alone, no child process: a grep or sed per label is one more process that a loaded Windows machine
# can lose, leaving that label empty.
# shellcheck disable=SC2034
entry_labels() {
    local l h pre on=0 tpl=() any=0 lines=()
    L_BITES="" L_INSTEAD="" L_WHY="" L_ADDED="" L_SLUG=no
    while IFS= read -r l || [[ -n "$l" ]]; do lines+=("${l%$'\r'}"); done <"$1"
    for l in "${lines[@]}"; do [[ "$l" == '### <'* ]] && { any=1; break; }; done
    for l in "${lines[@]}"; do
        if ((on)); then [[ "$l" == '#'* || -z "$l" ]] && break; tpl+=("$l")
        elif [[ "$l" == '### <'* ]] || { ((any == 0)) && [[ "$l" == '### '* ]]; }; then on=1; tpl+=("$l"); fi
    done
    for l in "${tpl[@]}"; do
        [[ "${l,,}" != *added*slug* ]] || L_SLUG=yes
        [[ "$l" == '- '?*:* ]] || continue
        # The bold form keeps its closing `**`; a plain label ends at the first colon.
        if [[ "$l" =~ ^-\ \*\*[^*]+:\*\* ]]; then pre="${BASH_REMATCH[0]}"; else pre="${l%%:*}:"; fi
        h="${l%%:*}"; h="${h,,}"
        [[ -n "$L_BITES" || "$h" != *'bites when'* ]] || L_BITES="$pre"
        [[ -n "$L_INSTEAD" || "$h" != *instead* ]] || L_INSTEAD="$pre"
        [[ -n "$L_WHY" || "$h" != *why* ]] || L_WHY="$pre"
        [[ -n "$L_ADDED" || "$h" != *added* ]] || L_ADDED="$pre"
    done
    : "${L_BITES:=- Bites when:}" "${L_INSTEAD:=- Instead:}" "${L_WHY:=- Why:}" "${L_ADDED:=- Added:}"
    [[ "${PEOPLE:-solo}" != shared ]] || L_SLUG=yes
    if [[ "$2" == global ]]; then L_BITES='- Bites when:'; L_INSTEAD='- Instead:'; L_WHY='- Why:'; L_ADDED='- Added:'; L_SLUG=yes; fi
}
private_file() {
    [[ ! -e "$1" ]] || return 0
    printf '%s\n' '# Private traps' '' \
        'Your own global traps, in the format of the public `traps.md`; every session reads the two files as' \
        'one list. `/trap global` and `/trap promote` write here.' '' \
        '### <the mistake it prevents>' '- Applies: all' '- Bites when:' '- Instead:' '- Why:' \
        '- Added: <YYYY-MM-DD> - <slug, or "from <project>">' 2>/dev/null >"$1"
}
# private_tracked <path>: <path> is a private/traps.md in a folder git tracks something of. Such a
# file waits for the user's commit; one in a private/ folder git tracks nothing of, and any other
# private file, is saved on this machine alone.
private_tracked() { [[ "$1" == */private/traps.md && -n "$(git -C "${1%/*}" ls-files -- . 2>/dev/null | head -n 1)" ]]; }
global_note() {
    if private_tracked "$1"; then
        echo "global: $1 on branch $(git -C "${1%/*}" branch --show-current 2>/dev/null || echo '(not a git repo)'), uncommitted; the commit is the user's (/save never commits it)"
    else
        echo "global: $1, not tracked; nothing to commit"
    fi
}
