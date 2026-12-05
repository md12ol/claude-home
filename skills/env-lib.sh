# shellcheck shell=bash
# Loads the project environment, hooks/env.sh's keys, into the script that sources it as shell
# variables, not exported: a project command the skill runs sees its own environment.
# Source it; do not run it.
#
#     . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"             # from skills/<skill>/<script>.sh
#     . "$(dirname "${BASH_SOURCE[0]}")/env-lib.sh"                # from a shared skills/<script>.sh
#     env_soft=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"  # the script handles a missing env.sh
#     env_locate=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"  # find env.sh and lib.sh, run nothing
#
# env.sh is the first of ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/env.sh, $HOME/.claude/hooks/env.sh
# and the nearest .claude/hooks/env.sh above $PWD (a project's own copy of the hooks). Sets
# env_path (that file, or "") and lib_path (the lib.sh beside it, or ""), then evaluates env.sh.
# With none found it prints the `NO ENV: ...` line and its instruction line and exits 1;
# with env_soft=1 it sets nothing more and returns, env_path "".
# A second sourcing in the same process or a subshell of it (env_run, env_guard) from the same
# directory, HOME and CLAUDE_CONFIG_DIR reuses the first evaluation: env.sh is slow on Windows.
# A new process evaluates again, so it sees a project.conf changed since.
#
# Also defines:
#   env_noenv_line               prints the `NO ENV: ...` line
#   env_guard <skill>            resolve.sh --guard <skill> on this environment: its `NO ENV` or
#                                `STOP` line and instruction line, then exit 1; else it returns with
#                                the `repo=NONE: ...` line, if any, in env_guard_note for the script
#                                to print after its own docs line
#   env_run <script> [args...]   runs a skills script in a subshell that reuses this environment
#   tool_path <path>             the path as the file tools resolve it: on Git Bash a /tmp/... (any
#                                path not /<drive>/...) becomes C:/...; elsewhere unchanged
#   env_restore                  re-exports the values the environment held for the keys env.sh
#                                overwrote (OS on Git Bash), for the subshell of a project command

_el_dir="${BASH_SOURCE[0]%/*}"; [[ "$_el_dir" != "${BASH_SOURCE[0]}" ]] || _el_dir=.

env_noenv_line() {
    local where="~/.claude/hooks/env.sh"
    [[ -z "${CLAUDE_CONFIG_DIR:-}" ]] || where="$CLAUDE_CONFIG_DIR/hooks/env.sh, $where"
    echo "NO ENV: neither $where nor a .claude/hooks/env.sh above $PWD"
}
env_guard() {
    env_guard_note="$(. "$_el_dir/resolve.sh" --guard "$1")" || { printf '%s\n' "$env_guard_note"; exit 1; }
}
env_run() { local s="$1"; shift; ( . "$s" "$@" ); }
# Git Bash mounts /tmp on the user's temp folder, but Claude's Read, Write and Edit tools resolve
# /tmp against the drive root (C:/tmp); /c/... they resolve correctly. So only a path outside the
# /<drive>/ form is rewritten, and only where cygpath exists.
tool_path() {
    if [[ "$1" == /* && ! "$1" =~ ^/[A-Za-z](/|$) ]] && command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"
    else printf '%s\n' "$1"; fi
}
env_restore() { [[ -z "${env_inherited:-}" ]] || eval "export $env_inherited"; }

_el_key="${CLAUDE_CONFIG_DIR:-}|$HOME|$PWD|${env_locate:-}"
if [[ "${_el_loaded:-}" != "$_el_key" ]]; then
    env_path=""
    for _el_c in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/env.sh" "$HOME/.claude/hooks/env.sh"; do
        [[ -f "$_el_c" ]] && { env_path="$_el_c"; break; }
    done
    _el_d="$PWD"
    while [[ -z "$env_path" ]]; do
        [[ -f "$_el_d/.claude/hooks/env.sh" ]] && { env_path="$_el_d/.claude/hooks/env.sh"; break; }
        [[ -n "$_el_d" && "$_el_d" != / ]] || break
        _el_d="${_el_d%/*}"
    done
    # The scripts that source this file read lib_path.
    # shellcheck disable=SC2034
    lib_path="${env_path:+${env_path%/*}/lib.sh}"
    if [[ -z "$env_path" ]]; then
        [[ -n "${env_soft:-}" ]] || {
            env_noenv_line
            echo "Nothing can be resolved without env.sh: stop, report this line and make no change and no gh call."
            exit 1
        }
    else
        if [[ -z "${env_locate:-}" ]]; then
            _el_out="$(bash "$env_path")"
            if [[ -z "${env_inherited+x}" ]]; then
                env_inherited=""
                while IFS= read -r _el_l; do
                    _el_k="${_el_l%%=*}"
                    [[ "$_el_k" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && -n "${!_el_k+x}" && "${!_el_k@a}" == *x* ]] \
                        && env_inherited+="$_el_k=${!_el_k@Q} "
                done <<<"$_el_out"
            fi
            eval "$_el_out"
        fi
        _el_loaded="$_el_key"
    fi
fi
