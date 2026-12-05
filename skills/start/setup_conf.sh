#!/usr/bin/env bash
# /start's set-up (setup.md steps 3 and 7): <target>/.claude/project.conf from the config repo's
# example, with only the keys the set-up settled rewritten in place (each keeps its comment),
# and all of work/: traps.md, decisions.md with the setup entry, issues/ when TRACKER_CLI=none and
# owners.txt when PEOPLE=shared.
#
#     CHOSE='...' WHY='...' REJECTED='...' AFFECTS='...' [TITLE='...'] [OWNERS='<email> <dir> <name>
#     ...'] bash setup_conf.sh <target> [KEY=value ...]
#
# The entry goes through /decide's append.sh, run from <target>/.claude; TITLE defaults to
# `Project setup`. Prints `wrote <conf>`, one `set: KEY="value"` per key, `not in the example, so not
# set: KEY` for a key the example lacks, a `wrote <file>` line per work/ file and `made <dir>` for
# issues/, then `--- keys ---` and the conf's non-comment lines. `STOP: <reason>` (exit 1) and
# nothing written when project.conf or work/ already exists, ../setup_refuse.sh refuses the target
# (a folder a project above serves, among others), the example is missing, a value holds
# a double quote (edit that one by hand), an entry field is empty, OWNERS is empty with
# PEOPLE=shared, or append.sh refuses the entry (its line follows the reason).
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
t="${1:-}"; shift || true
# shellcheck source=../env-lib.sh
. "$here/../env-lib.sh"
abs="$t"; [[ -z "$t" || "$t" == /* || "$t" =~ ^[A-Za-z]: ]] || abs="$PWD/$t"
[[ -n "$t" && -d "$t" ]] || { echo "STOP: no target directory $([[ -n "$abs" ]] && tool_path "$abs" || echo given)"; exit 1; }
repo="${CLAUDE_REPO:-}"; [[ -n "$repo" && -f "$repo/project.conf.example" ]] || repo="$(cd "$here/../.." && pwd)"
example="$repo/project.conf.example"
[[ -f "$example" ]] || { echo "STOP: no $(tool_path "$example")"; exit 1; }
conf="$t/.claude/project.conf" work="$t/.claude/work"
tc="$(tool_path "$conf")" tw="$(tool_path "$work")"
[[ ! -e "$conf" ]] || { echo "STOP: $tc already exists"; exit 1; }
[[ ! -e "$work" ]] || { echo "STOP: $tw already exists"; exit 1; }
# lib_path comes from env-lib.sh, which shellcheck does not follow here.
# shellcheck source=../../hooks/lib.sh disable=SC2154
. "$lib_path"
# shellcheck source=../setup_refuse.sh
. "$here/../setup_refuse.sh"
reason="$(setup_refusal "$(canon_dir "$t")")" && { echo "STOP: $reason"; exit 1; }
for kv in "$@"; do
    [[ "$kv" =~ ^[A-Z_][A-Z0-9_]*= ]] || { echo "STOP: '$kv' is not KEY=value"; exit 1; }
    [[ "${kv#*=}" != *'"'* ]] || { echo "STOP: ${kv%%=*}'s value holds a double quote: edit that key by hand"; exit 1; }
done
for f in CHOSE WHY REJECTED AFFECTS; do
    [[ -n "${!f:-}" ]] || { echo "STOP: $f is empty: the setup decision needs CHOSE, WHY, REJECTED and AFFECTS"; exit 1; }
done
setting() {
    local kv v=""
    for kv in "${args[@]}"; do [[ "${kv%%=*}" == "$1" ]] && v="${kv#*=}"; done
    [[ -n "$v" ]] || v="$(tr -d '\r' <"$example" | sed -nE "s/^$1=\"?([^\" ]*).*/\1/p" | head -1)"
    echo "$v"
}
args=("$@"); people="$(setting PEOPLE)" tracker="$(setting TRACKER_CLI)"
[[ "$people" != shared || -n "${OWNERS:-}" ]] || { echo "STOP: PEOPLE=shared needs OWNERS, one '<email> <dir> <display name>' line per address"; exit 1; }

made=""; [[ -d "$t/.claude" ]] || made=yes
undo() { rm -rf "$work"; rm -f "$conf" "$conf.tmp"; [[ -z "$made" ]] || rmdir "$t/.claude" 2>/dev/null; }
mkdir -p "$work" && tr -d '\r' <"$example" >"$conf" || { undo; echo "STOP: could not write $tc"; exit 1; }
log="wrote $tc"$'\n'
for kv in "$@"; do
    k="${kv%%=*}" v="${kv#*=}"
    if ! grep -qE "^$k=" "$conf"; then log+="not in the example, so not set: $k"$'\n'; continue; fi
    k="$k" v="$v" awk 'BEGIN { k = ENVIRON["k"]; v = ENVIRON["v"] }
        index($0, k "=") == 1 {
            rest = substr($0, length(k) + 2)
            if (rest ~ /^"/) rest = substr(rest, index(substr(rest, 2), "\"") + 2)
            else { match(rest, /^[^ \t]*/); rest = substr(rest, RLENGTH + 1) }
            $0 = k "=\"" v "\"" rest
        }
        { print }' "$conf" >"$conf.tmp" && mv "$conf.tmp" "$conf" || { undo; echo "STOP: could not write $tc"; exit 1; }
    log+="set: $k=\"$v\""$'\n'
done

# owners.txt first: append.sh's guard and its author both read the owner table.
if [[ "$people" == shared ]]; then printf '%s\n' "$OWNERS" >"$work/owners.txt" || { undo; echo "STOP: could not write $tw/owners.txt"; exit 1; }; fi
out="$(cd "$t/.claude" && PEOPLE="$people" TITLE="${TITLE:-Project setup}" SLUG=setup bash "$here/../decide/append.sh" 2>&1)"
grep -q '^appended to ' <<<"$out" || { undo; echo "STOP: the setup entry was not written, so nothing was:"; echo "$out"; exit 1; }
printf '# Traps\n' >"$work/traps.md"
printf '%s' "$log"
echo "wrote $tw/decisions.md"
echo "wrote $tw/traps.md"
if [[ "$tracker" == none ]]; then mkdir -p "$work/issues" && echo "made $tw/issues"; fi
[[ "$people" != shared ]] || echo "wrote $tw/owners.txt"
echo "--- keys ---"
grep -vE '^[[:space:]]*(#|$)' "$conf"
