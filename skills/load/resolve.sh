#!/usr/bin/env bash
# Step 0 of /load: skills/resolve.sh's lines, then, after a `docs=` line, ../task.sh's findings
# under `== task` (`(none)`: there is no task); before them `IGNORED: <file>: ...` when a light-mode
# handoff is left in a folder that has a full setup.
#
#     bash "${CLAUDE_SKILL_DIR}/resolve.sh"      # from the project (with SUB_REPOS, from the repo)
here="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
out="$(env_run "$here/../resolve.sh" load)"; printf '%s\n' "$out"
[[ "$out" == docs=* ]] || exit 0
lite="${CHECKOUT_DIR:-$PWD}/.claude-handoff.md"
[[ ! -f "$lite" ]] || echo "IGNORED: $(tool_path "$lite"): this folder has a full setup now, so this light-mode handoff is not read"
echo "== task"; t="$(env_run "$here/../task.sh" load)"; echo "${t:-(none)}"
