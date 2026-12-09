#!/usr/bin/env bash
# Runs every skills/<skill>/tests.sh against the scripts beside it, all at once, each in its own
# scratch dir, and prints their outputs in skill order.
#
#     bash ~/.claude/skills/test.sh [skill...]     # PASS/FAIL per case, a summary, exit 1 on any FAIL
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$(cd "$here/../hooks" && pwd)"
top="$(mktemp -d)"
[[ -n "$top" && -d "$top" ]] || { echo "no temp dir" >&2; exit 1; }
trap 'rm -rf -- "$top"' EXIT
total_pass=0 total_fail=0 skills=() pids=()
# A background job ignores SIGINT, so an interrupt would leave every test file writing into the
# tree the EXIT trap removes. Each runs in a process group of its own (set -m), which a kill of
# the group stops with all it started.
trap 'for j in "${pids[@]}"; do kill -TERM -- "-$j" 2>/dev/null; done; wait; exit 130' INT TERM HUP
# tests/<name>/tests.sh (install.sh's) and private/tests.sh run as more "skills", named by their
# folder; the second is a clone's own, where its private/ folder holds one.
for t in "$here"/*/tests.sh "$here"/../tests/*/tests.sh "$here/../private/tests.sh"; do
    [[ -f "$t" ]] || continue
    sk="$(basename "$(dirname "$t")")"
    if [[ $# -gt 0 ]]; then hit=0; for w in "$@"; do [[ "$w" == "$sk" ]] && hit=1; done; [[ $hit -eq 1 ]] || continue; fi
    skills+=("$sk")
    d="$top/$sk"; mkdir -p "$d/tmp" "$d/fixtures"
    set -m
    (
        cd "$d/tmp" || exit 1
        S="$S" TMP="$d/tmp" TEST_TMP="$d/tmp" TEST_FIXTURES="$d/fixtures" bash "$t" > "$d/out" 2>&1
        echo "$?" > "$d/rc"
    ) &
    pids+=("$!")
    set +m
done
wait
for sk in "${skills[@]}"; do
    d="$top/$sk"; p="" f="" rc="?"
    echo "== $sk"
    while IFS= read -r l || [[ -n "$l" ]]; do
        printf '%s\n' "$l"
        [[ "$l" =~ ^passed=([0-9]+)\ failed=([0-9]+)$ ]] && { p="${BASH_REMATCH[1]}"; f="${BASH_REMATCH[2]}"; }
    done < "$d/out"
    read -r rc < "$d/rc" 2>/dev/null
    [[ -n "$p" && -n "$f" ]] || { echo "FAIL $sk: stopped before its summary line (exit $rc)"; f=1; p=0; }
    total_pass=$((total_pass + p)); total_fail=$((total_fail + f))
done
for w in "$@"; do
    hit=0; for sk in "${skills[@]}"; do [[ "$sk" == "$w" ]] && hit=1; done
    [[ $hit -eq 1 ]] || { echo "FAIL no tests.sh named $w"; total_fail=$((total_fail + 1)); }
done
# -U: Git Bash's grep strips CRs from what it reads without it. $'\r' expands to nothing inside
# "$(...)", so it goes in through cr.
cr=$'\r'; crlf="$(grep -lU "$cr" "$here"/*/*.sh "$here"/*.sh)"; crlf="${crlf//"$here"\//}"
[[ -z "$crlf" ]] && echo "PASS no CRLF in skill scripts" || { echo "FAIL CRLF in: ${crlf//$'\n'/ }"; total_fail=$((total_fail + 1)); }
echo; echo "skills tested=${#skills[@]} passed=$total_pass failed=$total_fail"
[[ $total_fail -eq 0 ]]
