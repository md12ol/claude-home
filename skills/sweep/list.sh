#!/usr/bin/env bash
# Step 4 of /sweep: prints the sweep's list from the thread lines on stdin, so the list is a tool
# result /save step 3 can route, not prose a nested skill may skip.
#
#     MODE='<save, light, done or empty>' bash "${CLAUDE_SKILL_DIR}/list.sh" <<'EOF'
#     <kind>: <thread> -> <answer, or unanswered: <recommendation>>
#     EOF
#
# One line per thread, <kind> being Settled, Decision, Action or Trap; blank lines are ignored and
# CRLF input is read as LF. Prints `mode=<mode>` (`standalone` for an empty MODE), then
# `== sweep (<n> threads)` and the lines, Settled first, then Decision, Action and Trap, each kind
# in the order given; with no line, `== sweep (0 threads)` and `nothing missed`. With a mode other
# than standalone, save/route.sh's `== route` section follows the list. A line in any other form
# prints `BAD LINE: <text>` (every such line), then what to do, prints no list and exits 1; so does
# an unknown MODE, as `BAD MODE: <mode>`. A thread naming a file untracked in the docs repo, outside
# $WORK_CURRENT, as a whole path, prints as `DROPPED: <line>` before the list and is not counted:
# /save commits that file. DRY=1 prints only the BAD LINE and DROPPED lines and `dry run: <n>
# threads kept; ...`, exit 0, so the threads are filtered before any is asked. In a Claude Code
# session (CLAUDE_CODE_SESSION_ID set) where save/state.sh never ran, it prints `STEP 0 NOT RUN:
# ...` and the block to run, no list, and exits 1. A route.sh failure exits with its status.
set -uo pipefail
# Loops read pipes in this shell: under Git Bash a `< <(...)` can read another process's data.
shopt -s lastpipe
mode="${MODE:-standalone}"
case "$mode" in
    standalone|save|light|done) ;;
    *) cat >/dev/null; echo "BAD MODE: $mode; MODE is save, light, done or empty, the Skill argument /sweep was given; no list was printed."; exit 1 ;;
esac
# state.sh leaves this stamp: a sweep built on /load's or /check's output alone skipped its step 0.
sid="${CLAUDE_CODE_SESSION_ID:-}"; sid="${sid//[^A-Za-z0-9-]/}"
if [[ -n "$sid" && ! -e "${TMPDIR:-/tmp}/claude-step0-$sid" ]]; then
    cat >/dev/null
    echo "STEP 0 NOT RUN: this session never ran save/state.sh, so no list was printed. Run step 0, bash \"$(dirname "${BASH_SOURCE[0]}")/../save/state.sh\" sweep, read what it prints, then run this block again. If step 0 printed STAMP NOT WRITTEN, report that line and this one instead: a rerun fails the same way."
    exit 1
fi
kinds=(Settled Decision Action Trap)
form='^(Settled|Decision|Action|Trap): [^[:space:]].* -> ([^[:space:]].*)$'
lines=() bad=() dropped=()
while IFS= read -r l || [[ -n "$l" ]]; do
    l="${l%$'\r'}"
    l="$(sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' <<<"$l")"
    [[ -n "$l" ]] || continue
    if [[ "$l" =~ $form ]]; then
        answer="${BASH_REMATCH[2]}"
        if [[ "$answer" == unanswered* && ! "$answer" =~ ^unanswered:\ [^[:space:]] ]]; then bad+=("$l"); else lines+=("$l"); fi
    else
        bad+=("$l")
    fi
done
# sweep/SKILL.md step 1: the working docs are never a source of threads; prose alone did not hold.
env_soft=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
if [[ ${#lines[@]} -gt 0 && -n "${CLAUDE_DIR:-}" ]]; then
    git -C "$CLAUDE_DIR" ls-files --others --exclude-standard 2>/dev/null | mapfile -t untracked
    kept=()
    for l in "${lines[@]}"; do
        hit=""
        # Whole path tokens only, and only ones that look like a path, so an untracked file with a
        # short name (`notes`) does not drop every thread that uses the word.
        tr -c 'A-Za-z0-9_./-' '\n' <<<"$l" | sed -E 's/[.:]+$//' | grep -E '[/.]' | mapfile -t toks
        for f in "${untracked[@]}"; do
            # The task's own docs stay untracked until the first /save after /start commits them.
            [[ -n "$f" && "$f" != "${WORK_CURRENT:-work/current}/"* ]] || continue
            for w in "${toks[@]}"; do [[ "$w" == "$f" || "$w" == */"$f" ]] && { hit=1; break 2; }; done
        done
        if [[ -n "$hit" ]]; then dropped+=("$l"); else kept+=("$l"); fi
    done
    lines=("${kept[@]}")
fi
if [[ -n "${DRY:-}" ]]; then
    [[ ${#bad[@]} -eq 0 ]] || printf 'BAD LINE: %s\n' "${bad[@]}"
    [[ ${#dropped[@]} -eq 0 ]] || printf 'DROPPED: %s\n' "${dropped[@]}"
    echo "dry run: ${#lines[@]} threads kept; ask only those, then run the block without DRY"
    exit 0
fi
if [[ ${#bad[@]} -gt 0 ]]; then
    printf 'BAD LINE: %s\n' "${bad[@]}"
    echo "Rewrite each as <kind>: <thread> -> <answer, or unanswered: <recommendation>>, kind Settled, Decision, Action or Trap, and run the block again; no list was printed."
    exit 1
fi
if [[ ${#dropped[@]} -gt 0 ]]; then
    printf 'DROPPED: %s\n' "${dropped[@]}"
    echo "Each names a file untracked in the working docs: never a thread, /save commits it; not in the list below."
fi
echo "mode=$mode"
echo "== sweep (${#lines[@]} threads)"
[[ ${#lines[@]} -gt 0 ]] || { echo "nothing missed"; exit 0; }
sorted=()
for k in "${kinds[@]}"; do
    for l in "${lines[@]}"; do [[ "$l" == "$k: "* ]] && sorted+=("$l"); done
done
printf '%s\n' "${sorted[@]}"
[[ "$mode" == standalone ]] || printf '%s\n' "${sorted[@]}" | MODE="$mode" bash "$(dirname "${BASH_SOURCE[0]}")/../save/route.sh" || exit
exit 0
