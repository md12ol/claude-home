#!/usr/bin/env bash
# MACHINES=multi: compares the handoff's Machine: stamp with this machine and repo; read.sh prints
# these lines under `== machine`. Prints the stamp (or `no Machine: stamp`) with
# `(this machine: <host>)`, then, when the stamp carries a SHA, `SHA <sha> in history (code repo)`,
# `SHA <sha> in history (docs repo)` (a stamp may name either), `BEHIND: <sha> is on origin ...`
# when a fetch of the code repo's origin brought it, or
# `DIVERGED: <sha> not in this repo's history nor the docs repo's`.
#
#     bash "${CLAUDE_SKILL_DIR}/machine.sh"      # from the project
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
[[ -n "${WORK_CURRENT:-}" ]] || { if [[ "${PEOPLE:-}" == shared && -z "${OWNER_DIR:-}" ]]; then echo "STOP: git user.email '${GIT_EMAIL:-}' is not in work/owners.txt"; else echo "STOP: cd into one of: ${SUB_REPOS:-}"; fi; exit 1; }
m="$(grep -m1 '^\*\*Machine:\*\*' "$CLAUDE_DIR/$WORK_CURRENT/handoff.md" 2>/dev/null | tr -d '\r')"
# The name as machine_stamp in hooks/lib.sh writes it: a bare `hostname` prints a dotted name in
# full, and the machine that wrote the stamp would read as another.
host="$(hostname -s 2>/dev/null || uname -n 2>/dev/null || echo unknown)"
echo "${m:-no Machine: stamp}  (this machine: $host)"
sha="$(printf '%s' "$m" | grep -oE '\b[0-9a-f]{7,40}\b' | tail -1)"
has() { git -C "$1" cat-file -e "$sha^{commit}" 2>/dev/null; }
# Only the docs repo is pulled before this runs, so a commit another machine pushed to the code
# repo is missing here until a fetch; without one, being behind reads as diverged.
fetched() {
    local to=(); command -v timeout >/dev/null 2>&1 && to=(timeout 30)
    git -C "$PROJECT_DIR" remote get-url origin >/dev/null 2>&1 || return 1
    GIT_TERMINAL_PROMPT=0 ${to[@]+"${to[@]}"} git -C "$PROJECT_DIR" fetch -q origin >/dev/null 2>&1
    has "$PROJECT_DIR"
}
if [[ -n "$sha" ]]; then
    if has "$PROJECT_DIR"; then echo "SHA $sha in history (code repo)"
    elif has "$CLAUDE_DIR"; then echo "SHA $sha in history (docs repo)"
    elif fetched; then echo "BEHIND: $sha is on origin but not in this checkout (code repo, fetched now): pull it before working"
    else echo "DIVERGED: $sha not in this repo's history nor the docs repo's"; fi
fi
exit 0
