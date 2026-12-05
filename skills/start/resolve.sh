#!/usr/bin/env bash
# Step 0 of /start: skills/resolve.sh's lines, then, after a `docs=` line, ../task.sh's findings
# under `== task` (`(none)`: the way is clear), then the local/start.md addendum resolve.sh printed,
# last so that a long addendum cut off by length never hides a finding.
#
#     bash "${CLAUDE_SKILL_DIR}/resolve.sh"      # from the project (with SUB_REPOS, from the repo)
here="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
out="$(env_run "$here/../resolve.sh" start)"
[[ "$out" == docs=* ]] || { printf '%s\n' "$out"; exit 0; }
marker='--- local/start.md (wins over this file) ---'
if [[ "$out" == *$'\n'"$marker"* ]]; then
    printf '%s\n' "${out%%$'\n'"$marker"*}"; addendum="$marker${out#*$'\n'"$marker"}"
else printf '%s\n' "$out"; addendum=""; fi
echo "== task"; t="$(env_run "$here/../task.sh" start)"; echo "${t:-(none)}"
[[ -z "$addendum" ]] || printf '%s\n' "$addendum"
