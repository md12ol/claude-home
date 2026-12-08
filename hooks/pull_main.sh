#!/usr/bin/env bash
# Fast-forwards the working docs and, when main is checked out, the code repo. Run by session_start.sh
# when MACHINES=multi (more than one machine or person writes the same docs).
#
#     cd <project> && bash pull_main.sh
#     bash pull_main.sh --config <config repo>    the config repo alone, main only; fast-forwarded only
#                                                 with the marker file <config dir>/auto-update
#
# Docs repo: $CLAUDE_DIR, when it is its own git clone on DOCS_BRANCH. Code repo: the main checkout,
# only with main, master or the branch origin/HEAD names checked out, and not when it is the config
# repo (--config covers that).
# Only ever `merge --ff-only`; never merges, rebases or discards. An unreachable origin is silent; a
# repo that cannot fast-forward gets one line. Exit 0.

set -uo pipefail
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# --config <dir>: the config repo alone (every session start, before any project is resolved), and
# only with main checked out: a branch under test stays where it is. Fast-forwarded where the marker
# file is; elsewhere one "commits behind" line when origin/main is ahead.
if [[ "${1:-}" == --config ]]; then
    cfg="${2:-}"
    [[ -n "$cfg" && "$(git -C "$cfg" symbolic-ref --short -q HEAD 2>/dev/null)" == main ]] || exit 0
    git -C "$cfg" remote get-url origin >/dev/null 2>&1 || exit 0
    # Every session start would pay this fetch, and the config repo changes far less often than
    # sessions start, so a recent FETCH_HEAD stands in for it: no fetch, only the fast-forward to the
    # origin/main that fetch left.
    fresh=""; fh="$cfg/.git/FETCH_HEAD"
    if [[ -f "$fh" ]]; then
        mt="$(stat -c %Y "$fh" 2>/dev/null || stat -f %m "$fh" 2>/dev/null)"
        printf -v now '%(%s)T' -1
        [[ "$mt" =~ ^[0-9]+$ ]] && (( now - mt < 600 )) && fresh=nofetch
    fi
    # A release goes live only where the machine's owner opted in with the marker file, which /setup
    # makes. Elsewhere the clone is fetched and left alone.
    if [[ -e "${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}/auto-update" ]]; then
        ff_only "$cfg" main "the config repo" $fresh
        exit 0
    fi
    [[ -n "$fresh" ]] || git -C "$cfg" fetch origin main --quiet 2>/dev/null || exit 0
    counts="$(git -C "$cfg" rev-list --left-right --count HEAD...origin/main 2>/dev/null)"
    [[ "$counts" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]] || exit 0
    ahead="${BASH_REMATCH[1]}" behind="${BASH_REMATCH[2]}"
    if (( behind > 0 && ahead == 0 )); then
        s=s; (( behind == 1 )) && s=""
        echo "config repo: $behind commit$s behind; pull when ready"
    elif (( behind > 0 )); then
        echo "pull_main: the config repo has commits origin/main doesn't; left untouched, push or resolve by hand"
    fi
    exit 0
fi

claude_resolve "$PWD" || exit 0
skip_if_project_hook "pull_main.sh" "$PWD"
load_conf

toplevel_is() {  # toplevel_is <dir>: <dir> is the top of its own git repository
    local top
    top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
    [[ "$(phys_dir "$(to_posix "$top")")" == "$(phys_dir "$1")" ]]
}

docs_phys="$(phys_dir "$CLAUDE_DIR")"
if toplevel_is "$CLAUDE_DIR" && [[ "$(git -C "$CLAUDE_DIR" symbolic-ref --short -q HEAD)" == "$DOCS_BRANCH" ]]; then
    ff_only "$CLAUDE_DIR" "$DOCS_BRANCH" ".claude"
fi

# Inside .claude the "checkout" is the docs repo itself; the code repo is then the project dir.
code="${CHECKOUT_DIR:-}"
if [[ -z "$code" || "$(phys_dir "$code")" == "$docs_phys" ]]; then
    code=""
    toplevel_is "$PROJECT_DIR" && code="$PROJECT_DIR"
fi
# The config repo as the project (a session in it): --config already ran for this checkout.
cfg="$(config_dir)" && [[ -n "$code" && "$(phys_dir "$code")" == "$(phys_dir "$cfg")" ]] && code=""
if [[ -n "$code" ]]; then
    br="$(git -C "$code" symbolic-ref --short -q HEAD)"
    if [[ "$br" == main || "$br" == master ]] ||
       [[ -n "$br" && "origin/$br" == "$(git -C "$code" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)" ]]; then
        ff_only "$code" "$br" "$br"
    fi
fi
exit 0
