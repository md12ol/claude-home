#!/usr/bin/env bash
# Works out which traps file a new entry goes to and in which format. Used by /trap before the entry is written.
#
#     SCOPE=project|global [TRAP_REC=project|global] bash shape.sh   # SCOPE and TRAP_REC default to project
#     ADDENDUM=1 bash shape.sh                # the guard and local/trap.md only; writes nothing
#
# First `resolve.sh --guard trap`: a family root, a missing .claude, an unknown owner or a per-repo
# root prints its `STOP: ...` (or `NO ENV: ...`) line and the instruction line, and exits 1 with
# nothing read or written. Otherwise prints the project's local/trap.md first when there is one, then
#     scope=<project|global> file=<path> labels: <bites> | <instead> | <why> | <added> - slug=<yes|no>
# then the titles to check for a duplicate, each `<line>:### <title>` under a `== titles in <path>
# (<n>)` header: the project file's, then each global file's, the public traps.md and the private
# file where they exist (all of their titles with SCOPE=global, else under `== titles in <path>
# applying on <os> (<n>)` those whose Applies: names this OS or all). A global entry goes to the
# private file (GLOBAL_TRAPS_PRIVATE), which need not exist yet: append.sh makes it.
# The labels are copied from the template at the top of the file (or its first entry), and are what
# append.sh writes. With no config repo, either scope prints `no global traps file here:
# writing the project file` first and uses the project file, which is created with the default
# template when missing. With project scope and a config repo, the scope question with its two
# options, the TRAP_REC one listed first and marked recommended, follows the scope line under
# `== scope question`, for the report to quote when it could not be asked. Exits 0 past the guard.
set -uo pipefail
here="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=../env-lib.sh
. "$here/../env-lib.sh"
env_guard trap
# shellcheck source=labels.sh
. "$here/labels.sh"
if [[ -f "$CLAUDE_DIR/local/trap.md" ]]; then echo "--- local/trap.md (wins over this file) ---"; cat "$CLAUDE_DIR/local/trap.md"
elif [[ -n "${ADDENDUM:-}" ]]; then echo "no local/trap.md"; fi
# Step 0 reads the addendum before the reproducer, when nothing may be written yet.
[[ -z "${ADDENDUM:-}" ]] || exit 0
scope="${SCOPE:-project}"
g="${GLOBAL_TRAPS_PRIVATE:-}"
[[ -z "$g" ]] && { echo "no global traps file here: writing the project file"; scope=project; }
if [[ "$scope" == global ]]; then f="$g"; else
    f="$CLAUDE_DIR/work/traps.md"
    [[ -f "$f" ]] || printf '# Traps\n\n### <the mistake it prevents>\n- Bites when:\n- Instead:\n- Why:\n- Added: <YYYY-MM-DD>\n' >"$f"
fi
if [[ -e "$f" ]]; then entry_labels "$f" "$scope"; else entry_labels /dev/null "$scope"; fi
fp="$(tool_path "$f")"; gp="$(tool_path "$g")"
echo "scope=$scope file=$fp labels: $L_BITES | $L_INSTEAD | $L_WHY | $L_ADDED - slug=$L_SLUG"
if [[ "$scope" == project && -n "$g" ]]; then
    echo "== scope question (print it whole in the report when it was not asked)"
    echo "Which traps file should this entry go to?"
    po="Project ($fp)" pn="only this project's sessions see it, and /save commits it."
    go="Global ($gp)" gn="every session on this machine reads it; the commit is yours."
    private_tracked "$g" || gn="every session on this machine reads it; not tracked, so nothing to commit."
    if [[ "${TRAP_REC:-project}" == global ]]; then
        echo "  a. $go (Recommended): $gn"; echo "  b. $po: $pn"
    else
        echo "  a. $po (Recommended): $pn"; echo "  b. $go: $gn"
    fi
    echo "To move it later: /trap promote <title>"
fi
titles() { tr -d '\r' <"$1" | grep -n '^### [^<]'; }
pf="$CLAUDE_DIR/work/traps.md"
if [[ -f "$pf" ]]; then echo "== titles in $(tool_path "$pf") ($(titles "$pf" | grep -c .))"; titles "$pf"; fi
# lib_path comes from env-lib.sh, which shellcheck does not follow here.
# shellcheck source=../../hooks/lib.sh disable=SC2154
if [[ -z "$g" ]] || ! . "$lib_path" || ! global_traps_scan; then exit 0; fi
for gf in "${GT_FILES[@]}"; do
    out="" n=0
    for i in "${!GT_TITLE[@]}"; do
        [[ "${GT_FILE[i]}" == "$gf" ]] && { [[ "$scope" == global ]] || ((GT_HERE[i])); } || continue
        out+="${GT_LINE[i]}:${GT_TITLE[i]}"$'\n'; n=$((n + 1))
    done
    if [[ "$scope" == global ]]; then echo "== titles in $(tool_path "$gf") ($n)"
    else echo "== titles in $(tool_path "$gf") applying on $OS ($n)"; fi
    printf '%s' "$out"
done
exit 0
