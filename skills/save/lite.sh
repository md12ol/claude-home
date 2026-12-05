#!/usr/bin/env bash
# The light-mode /save: rewrites .claude-handoff.md from the sections on stdin, in the folder
# resolve.sh's `LITE: file=<path>` line names. Writes that one file, and nothing where resolve.sh
# printed no LITE line.
#
#     bash lite.sh <<'EOF'
#     ## Where things stand
#     ...
#     ## Start here
#     ...
#     ## Open items
#     ...
#     ## Log
#     <one line>
#     EOF
#
# Prints `saved: <file> (<n> log entries)`. `BAD INPUT: <why>` or `NOT LIGHT: <resolve line>`: exit 1
# and no write; `NOT WRITTEN: <file>`: exit 1, the write itself failed. The Log keeps the newest 20 entries; an existing file's line endings are kept.
set -uo pipefail
here="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
verdict="$(env_run "$here/../resolve.sh" save)"
verdict="${verdict%%$'\n'*}"
if [[ "$verdict" != "LITE: file="* ]]; then cat >/dev/null; echo "NOT LIGHT: $verdict"; exit 1; fi
f="${verdict#LITE: file=}"
bad() { echo "BAD INPUT: $1; nothing written"; exit 1; }

names=("Where things stand" "Start here" "Open items" "Log")
declare -A body
cur=""
while IFS= read -r l || [[ -n "$l" ]]; do
    l="${l%$'\r'}"
    if [[ "$l" == "## "* ]]; then
        cur="${l#\#\# }"; known=""
        for n in "${names[@]}"; do [[ "$n" == "$cur" ]] && known=1; done
        [[ -n "$known" ]] || bad "unknown section '$cur'"
        continue
    fi
    [[ -n "$cur" ]] && body[$cur]+="$l"$'\n'
done
for n in "${names[@]}"; do
    t="${body[$n]:-}"
    while [[ "$t" == $'\n'* ]]; do t="${t#$'\n'}"; done
    while [[ "$t" == *$'\n' ]]; do t="${t%$'\n'}"; done
    [[ -n "$t" ]] || bad "section '$n' is empty"
    body[$n]="$t"
done
[[ "${body[Log]}" != *$'\n'* ]] || bad "the Log section is one line"

old=() eol=$'\n'
if [[ -f "$f" ]]; then
    in_log=""; first=1
    while IFS= read -r l || [[ -n "$l" ]]; do
        [[ -n "$first" && "$l" == *$'\r' ]] && eol=$'\r\n'
        first=""
        l="${l%$'\r'}"
        [[ -n "$in_log" && "$l" == "- "* ]] && old+=("$l")
        [[ "$l" == "## Log" ]] && in_log=1
    done <"$f"
fi
today="$(date +%F)"
entry="${body[Log]}"
[[ "$entry" =~ ^-?[[:space:]]*[0-9]{4}-[0-9]{2}-[0-9]{2}:[[:space:]]*(.*)$ ]] && entry="${BASH_REMATCH[1]}"
log=("- $today: $entry" "${old[@]:0:19}")

dir="${f%/*}"
text="# Handoff: $today, ${dir##*/}"$'\n'
for n in "Where things stand" "Start here" "Open items"; do text+=$'\n'"## $n"$'\n\n'"${body[$n]}"$'\n'; done
text+=$'\n'"## Log"$'\n\n'
text+="$(printf '%s\n' "${log[@]}")"$'\n'
[[ "$eol" == $'\n' ]] || text="${text//$'\n'/$eol}"
printf '%s' "$text" 2>/dev/null >"$f" || { echo "NOT WRITTEN: $f"; exit 1; }
echo "saved: $f (${#log[@]} log entries)"
