#!/usr/bin/env bash
# Ticks a plan task or adds a line under it, keeping the plan's line endings (planlib.sh's
# plan_mark and plan_append), so no session edits a plan with `sed -i`.
#
#     MATCH='<text only that task line holds>' MARK='<x, ~ or a space>' NOTE='<evidence>' bash edit.sh
#     MATCH='<text only that task line holds>' APPEND='<the line>' bash edit.sh
#
# MARK sets the marker of the one task line (`- [ ]`, `* [~]`, `1. [x]`) holding MATCH, drops an old
# `(unverified since <date>)`, stamps a new one for `~`, appends NOTE when given, and prints `MARKED
# <n>: <line>`. APPEND adds the line under that task, after its indented continuation lines and
# indented to its text, and prints `APPENDED <n>: <line>`; MATCH='' appends at the end of the file.
# Both may be given: the mark first. Then `kept: CRLF line endings` or `kept: LF line endings`.
# `NO MATCH: ...` or `AMBIGUOUS: ...` with the candidate lines: nothing changed, exit 1. PLAN=<file>
# edits that file instead of <docs>/<current>/plan.md.
set -uo pipefail
[[ -n "${MARK:-}" || -n "${APPEND:-}" ]] || { echo "usage: MATCH='<text>' MARK='<x, ~ or a space>' [NOTE='<evidence>'] | APPEND='<line>' bash edit.sh" >&2; exit 2; }
# shellcheck source=planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/planlib.sh"
plan="${PLAN:-}"
if [[ -z "$plan" ]]; then
    # shellcheck source=../env-lib.sh
    . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
    [[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
    [[ -n "${WORK_CURRENT:-}" ]] || { echo "STOP: no task directory here; run step 0 and do what it says"; exit 1; }
    plan="$CLAUDE_DIR/$WORK_CURRENT/plan.md"
fi
if [[ -n "${MARK:-}" ]]; then plan_mark "$plan" "${MATCH:-}" "$MARK" "${NOTE:-}" || exit 1; fi
if [[ -n "${APPEND:-}" ]]; then plan_append "$plan" "${MATCH:-}" "$APPEND" || exit 1; fi
if [[ $(tr -cd '\r' < "$plan" | wc -c) -gt 0 ]]; then echo "kept: CRLF line endings"; else echo "kept: LF line endings"; fi
