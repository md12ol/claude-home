#!/usr/bin/env bash
# What the work directory holds, one line per finding; load/resolve.sh and start/resolve.sh run it
# after a `docs=` line. Nothing printed: no task (load), or the way is clear (start).
#   load:  `CURRENT: <plan heading>`, `LEFTOVERS: <files>`, `PARKED <slug>: <blocker>`,
#          `NO WORK DIR: <dir>: <which case>` (the owner's or repo's work directory does not exist)
#   start: `NO SPEC` (ISSUES=required without spec.md), `UNFINISHED: <plan heading>`,
#          `LEFTOVERS: <files>`, `PARKED <slug>: <blocker>`
# LEFTOVERS is a current/ with files but no plan.md. A blocker is the parked handoff's `Blocked on:`
# paragraph, bold or plain, wrapped lines joined. With no work directory to read (no .claude/, an
# unknown owner, a per-repo project's root) it prints one `STOP:` line and exits 1.
#
#     bash task.sh load|start      # from the project (with SUB_REPOS, from the repo)
set -uo pipefail
mode="${1:-load}"
# shellcheck source=env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
[[ -n "${WORK_CURRENT:-}" ]] || { if [[ "${PEOPLE:-}" == shared && -z "${OWNER_DIR:-}" ]]; then echo "STOP: git user.email '${GIT_EMAIL:-}' is not in work/owners.txt"; else echo "STOP: cd into one of: ${SUB_REPOS:-}"; fi; exit 1; }
c="$CLAUDE_DIR/$WORK_CURRENT"; p="$CLAUDE_DIR/$WORK_PARKED"
case "$mode" in
    load)  live=CURRENT ;;
    start) live=UNFINISHED; [[ "$ISSUES" == required && ! -f "$CLAUDE_DIR/spec.md" ]] && echo "NO SPEC" ;;
    *)     echo "usage: bash task.sh load|start" >&2; exit 2 ;;
esac
[[ -f "$c/plan.md" ]] && echo "$live: $(head -1 "$c/plan.md" | tr -d '\r')"
[[ -d "$c" && ! -f "$c/plan.md" && -n "$(ls -A "$c" 2>/dev/null)" ]] && echo "LEFTOVERS: $(ls -A "$c" | tr '\n' ' ')"
for d in "$p"/*/; do [[ -d "$d" ]] || continue
  b="$(tr -d '\r' 2>/dev/null <"$d/handoff.md" | awk '!p && /^(\*\*)?Blocked on:(\*\*)?/ { p = 1; sub(/^(\*\*)?Blocked on:(\*\*)? */, ""); printf "%s", $(0); next } p && (/^$/ || /^\*\*/ || /^#/ || /^- /) { exit } p { printf " %s", $(0) } END { if (p) print "" }')"
  echo "PARKED $(basename "$d"): ${b:-(no blocker recorded)}"
done
if [[ "$mode" == load && ! -d "$(dirname "$c")" ]]; then
  w="$(dirname "$c")"
  if [[ "${PEOPLE:-}" == shared && ! -d "$(dirname "$w")" ]]; then why="an incomplete install: $(tool_path "$(dirname "$w")") is missing"
  elif [[ "${PEOPLE:-}" == shared ]]; then why="the owner ${OWNER_NAME:-$(basename "$w")} has not started a task here yet"
  else why="nobody has started a task here yet"; fi
  echo "NO WORK DIR: $(tool_path "$w"): $why"
fi
exit 0
