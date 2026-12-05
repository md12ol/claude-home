#!/usr/bin/env bash
# /save step 3: prints where each sweep line goes and the text to write there, so the save carries
# out a table instead of judging each thread. sweep/list.sh runs it after the list.
#
#     printf '%s\n' '<kind>: <thread> -> <answer>' ... | MODE=<save|done|light> bash route.sh
#
# Prints `== route (mode=<mode>)`, then one `<destination>: <text>` line per sweep line, in order:
#   fix in its file           Settled: write it where it belongs, or fix the doc or number
#   Skill decide, answered    a Decision with its answer, recorded without asking
#   Skill decide, ask         an unanswered Decision (mode save), with its recommendation
#   plan open question        a Decision left open, or unanswered in mode done (a Trap there too)
#   plan task                 an Action recorded, or unanswered
#   issue (step 5)            an Action whose answer names an issue
#   strike                    an Action dropped: strike it where it was written, with the reason
#   Skill trap                a Trap to record (`/trap <text>`) or retire (`/trap retire <text>`)
#   handoff open question     an unanswered Trap (mode save)
#   nothing                   a Trap dropped (in mode light, anything dropped)
#   open item                 mode light: a line not Settled or dropped, a bullet under Open items
#   where things stand        mode light: a Settled line
# and, when any line goes to /decide, `Skill decide once, with every "Skill decide" line above`.
set -uo pipefail
mode="${MODE:-save}"
form='^(Settled|Decision|Action|Trap): (.*) -> (.*)$'
echo "== route (mode=$mode)"
decide=""
while IFS= read -r l || [[ -n "$l" ]]; do
    l="${l%$'\r'}"
    [[ "$l" =~ $form ]] || continue
    kind="${BASH_REMATCH[1]}" t="${BASH_REMATCH[2]}" a="${BASH_REMATCH[3]}" rec=""
    shopt -s nocasematch
    [[ "$a" == unanswered:* ]] && rec="${a#unanswered: }"
    if [[ "$mode" == light ]]; then
        if [[ -n "$rec" ]]; then echo "open item: - $t (recommended: $rec)"
        elif [[ "$kind" == Settled ]]; then echo "where things stand: $t -> $a"
        elif [[ "$a" == drop* ]]; then echo "nothing: $t (dropped)"
        else echo "open item: - $t ($a)"; fi
        shopt -u nocasematch; continue
    fi
    case "$kind" in
        Settled) echo "fix in its file: $t -> $a" ;;
        Decision)
            if [[ -n "$rec" && "$mode" == done ]]; then echo "plan open question: - $t (sweep, recommended: $rec)"
            elif [[ -n "$rec" ]]; then echo "Skill decide, ask: $t; recommended: $rec"; decide=1
            elif [[ "$a" == "leave it open"* ]]; then echo "plan open question: - $t"
            else echo "Skill decide, answered: $t; answer: $a"; decide=1; fi ;;
        Action)
            if [[ -n "$rec" ]]; then echo "plan task: - [ ] $t (sweep, recommended: $rec)"
            elif [[ "$a" == drop* ]]; then echo "strike: $t ($a)"
            elif [[ "$a" == "record it as an issue"* || "$a" == file* ]]; then echo "issue (step 5): $t"
            else echo "plan task: - [ ] $t"; fi ;;
        Trap)
            if [[ -n "$rec" && "$mode" == done ]]; then echo "plan open question: - $t (sweep, recommended: $rec)"
            elif [[ -n "$rec" ]]; then echo "handoff open question: - $t (recommended: $rec)"
            elif [[ "$a" == retire* ]]; then echo "Skill trap: /trap retire $t"
            elif [[ "$a" == drop* ]]; then echo "nothing: $t (dropped)"
            else echo "Skill trap: /trap $t"; fi ;;
    esac
    shopt -u nocasematch
done
[[ -z "$decide" ]] || echo 'Skill decide once, with every "Skill decide" line above'
exit 0
