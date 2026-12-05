#!/usr/bin/env bash
# Step 0 of /done: the shared skills/resolve.sh line, then the archive slug and the task branch.
#
#     bash "${CLAUDE_SKILL_DIR}/resolve.sh"
#
# Prints resolve.sh's output and stops there unless its first line is `docs=...`. Then slug.sh's
# lines (`slug=<slug> from=branch`, `slug=<slug> from=heading` or `NO PLAN: <path>`, and `TAKEN:
# ...` when that archive directory exists) and branch.sh's (`branch=<branch> main=<main>`, the
# `default:` or `candidates:` line when the plan names none, `unmerged commits:` and their list when
# the branch exists locally, then `checkout: <dir> (<branch>)` or `NO CHECKOUT: ...`).
here="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
verdict="$(env_run "$here/../resolve.sh" done)"
printf '%s\n' "$verdict"
[[ "$verdict" == docs=* ]] || exit 0
env_run "$here/slug.sh"
env_run "$here/branch.sh"
