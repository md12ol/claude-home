#!/usr/bin/env bash
# Prints the project environment as shell assignments to eval; a skill script loads them through
# skills/env-lib.sh, which finds this file:
#
#     eval "$(bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/env.sh")"          # from the current directory
#     eval "$(bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/env.sh" <dir>)"    # from <dir>
#
# Always exits 0. Outside a project CLAUDE_DIR is "" and MANAGED=no; every key still has its default.
# Paths in WORK_CURRENT / WORK_PARKED are relative to CLAUDE_DIR and "" when the skill must stop
# (unknown owner on a shared project, or a per-repo project's root: cd into a repo first).
# OS is windows, linux or macos; GLOBAL_TRAPS is the config repo's public traps.md, "" where there is
# none; GLOBAL_TRAPS_PRIVATE is the private traps file new global entries go to, existing or not
# (lib.sh, _traps_private), "" with no config repo.
set -uo pipefail
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

claude_resolve "${1:-$PWD}" || true
load_conf "${1:-$PWD}"
resolve_owner
# Both are printed by the loop below through ${!k}, which shellcheck cannot see.
# shellcheck disable=SC2034
if is_windows; then OS=windows; else OS="$(os_name)"; fi
# shellcheck disable=SC2034
GLOBAL_TRAPS="" GLOBAL_TRAPS_PRIVATE=""
# shellcheck disable=SC2034
if cfg="$(traps_config_dir)"; then
    [[ ! -f "$cfg/traps.md" ]] || GLOBAL_TRAPS="$cfg/traps.md"
    _traps_private "$cfg" && GLOBAL_TRAPS_PRIVATE="$_TP"
fi

# Git Bash mounts /tmp on the user's temp folder, but Claude's file tools resolve /tmp against the
# drive root, so a path outside the /<drive>/ form is printed as C:/..., as env-lib.sh's tool_path
# prints it. One cygpath call converts them all, and none runs when every path is /<drive>/...
if command -v cygpath >/dev/null 2>&1; then
    conv=() vals=()
    for k in CLAUDE_DIR PROJECT_DIR CHECKOUT_DIR CLAUDE_REPO WORKTREES_ROOT GLOBAL_TRAPS GLOBAL_TRAPS_PRIVATE; do
        v="${!k:-}"
        [[ "$v" == /* && ! "$v" =~ ^/[A-Za-z](/|$) ]] && { conv+=("$k"); vals+=("$v"); }
    done
    # At most seven paths, so a here-string: under Git Bash a `< <(...)` can read another process's data.
    if ((${#conv[@]})) && out="$(cygpath -m -- "${vals[@]}")" && mapfile -t vals <<<"$out" && ((${#vals[@]} == ${#conv[@]})); then
        for i in "${!conv[@]}"; do printf -v "${conv[i]}" '%s' "${vals[i]}"; done
    fi
fi

# Quoted in this shell: a $(...) per key would fork once per key, which is slow on Windows.
for k in CLAUDE_DIR PROJECT_DIR CHECKOUT_DIR CLAUDE_REPO WORKTREES_ROOT REPO WORK_CURRENT WORK_PARKED \
         OWNER_DIR OWNER_NAME OWNER_EMAIL GIT_EMAIL TRACKER_REPO MANAGED \
         PEOPLE MACHINES SUB_REPOS WORK_PER_REPO ISSUES TRACKER_CLI TRACKER_FIRST MERGE BRANCH_PATTERN \
         WORKTREES BLOCK_MAIN PUSH_WARN TEST_CMD BUILD_CMD LINT_CMD FMT_CMD DOCS_REPO_URL DOCS_REPO_NAME \
         DOCS_BRANCH HOST NEEDS_RULING_LABEL KIND_LABELS LABELS_DERIVED PROJECT_NAME OS GLOBAL_TRAPS GLOBAL_TRAPS_PRIVATE; do
    v="${!k:-}"
    printf "%s='%s'\n" "$k" "${v//\'/\'\\\'\'}"
done
exit 0
