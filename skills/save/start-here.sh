#!/usr/bin/env bash
# Refuses a handoff whose Start here waits on someone's answer, so the next session never takes the
# unasked question as a yes.
#
#     bash start-here.sh <handoff.md> [<name to print>]
#
# Silent with exit 0 when the Start here is clear or the file has none. Otherwise prints
# `GATED: <name>:<line>: <text>` and `save: not committed (<name>'s Start here waits on an answer;
# ...)`, exit 1. Only a short list of plain gating phrases counts; a Start here whose action is
# to ask (it opens with "ask") passes.
set -uo pipefail
f="${1:?usage: bash start-here.sh <handoff.md> [<name>]}"; name="${2:-$1}"
[[ -f "$f" ]] || exit 0
# The block runs from the **Start here:** line to the next blank line or **Label:** line.
block="$(tr -d '\r' < "$f" | awk '
  /^[[:space:]]*\*\*Start here:\*\*/ { on = 1; n = NR; sub(/^[[:space:]]*\*\*Start here:\*\*[[:space:]]*/, ""); t = $0; next }
  on && (/^[[:space:]]*$/ || /^[[:space:]]*\*\*[^*]+:\*\*/) { exit }
  on { sub(/^[[:space:]]+/, ""); t = t " " $0 }
  END { if (n) print n, t }')"
read -r n text <<<"$block"
[[ -n "${n:-}" ]] || exit 0
shopt -s nocasematch
[[ "$text" =~ ^\`?ask[[:space:]] ]] && exit 0
# Confirming with a command waits on nobody.
text="$(sed -E 's/[Cc][Oo][Nn][Ff][Ii][Rr][Mm](s|ed|ing)? ((it|this|that) )?[Ww][Ii][Tt][Hh] `[^`]*`//g' <<<"$text")"
# Git Bash's regex has no \b: word edges are spelled out; /ask and --ask are a skill and a flag.
gate='confirm(s|ed|ing)? ((it|this|that) )?with|wait(s|ing)? (for|on) |(^|[^a-z/-])ask |go-ahead|sign-off|once approved'
[[ "$text" =~ $gate ]] || exit 0
echo "GATED: $name:$n: ${BASH_REMATCH[0]}"
echo "save: not committed ($name's Start here waits on an answer; move that step under **Open questions:** and make Start here the first action that needs none, then run this again)"
exit 1
