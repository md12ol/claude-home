#!/usr/bin/env bash
# Step 0 of load, start, park, save, done and sweep: resolves the project from the working directory
# and prints the line that decides the step. Most skills call it through a shim beside them.
#
#     bash resolve.sh <skill>          # from the project (with SUB_REPOS, from the repo), never from .claude/
#     bash resolve.sh --guard <skill>  # first call of a step-0 script that prints its own docs line
#                                      # (decide/context.sh, trap/shape.sh)
#
# Prints one of `NO ENV: ...` (no env.sh anywhere), `STOP: <reason>`, or
# `docs=<.claude> project=<dir> current=<dir> parked=<dir> issues=<mode> tracker=<cli>[ repo=<owner/repo>|NONE ...] merge=<mode>`
# (`repo=` only with tracker=gh; NONE means no gh call may be made). The line after `NO ENV`, `STOP`
# or a `repo=NONE` docs line says what the session does about it, and binds it: after `repo=NONE`
# no gh command runs in any form until the user names a repo. Then,
# when $CLAUDE_DIR/local/<skill>.md exists, a `--- local/<skill>.md ... ---` header and its contents.
# Only save and load, in a folder lib.sh's lite_dir finds no project setup serving: the first line
# is `LITE: file=<path>` in place of a STOP, then an instruction line and, under
# `== .claude-handoff.md`, `modified: <YYYY-MM-DD HH:MM>` and the file, or `nothing saved here`; at the home folder or a filesystem root,
# a STOP saying so. Only start, after the STOP of such a folder or of a family root: `SETUP: <the folder
# lite_dir names>`, where /start may set a project up, or `SETUP: refused: <reason>` where
# setup_refuse.sh refuses it (the home folder, a worktree root, a folder above projects, and more). With --guard: the `NO ENV` or `STOP` line and its instruction line, exit 1; otherwise only the
# `repo=NONE: ...` line where there is one (no docs line, no local/<skill>.md), exit 0.
set -uo pipefail
guard=no; [[ "${1:-}" == --guard ]] && { guard=yes; shift; }
skill="${1:?usage: bash resolve.sh [--guard] <skill>}"
# shellcheck source=env-lib.sh
env_soft=1 . "$(dirname "${BASH_SOURCE[0]}")/env-lib.sh"
repo_none_line() {
    [[ "${TRACKER_CLI:-}" == gh && -z "${TRACKER_REPO:-}" && -n "${CLAUDE_DIR:-}" ]] || return 0
    local base with="" r
    # Sub-repos sit beside the physical .claude, whatever symlink led here.
    base="$(cd "$CLAUDE_DIR" && cd "$(pwd -P)/.." && pwd)"
    for r in ${SUB_REPOS:-}; do git -C "$base/$r" remote get-url origin >/dev/null 2>&1 && with="$with $r"; done
    if [[ -n "$with" ]]; then echo "repo=NONE: no gh call, with -R or without; cd into one of:$with"
    elif [[ -n "${SUB_REPOS:-}" ]]; then echo "repo=NONE: no gh call, with -R or without; none of $SUB_REPOS has an origin, so ask which repo the issues live on"
    else echo "repo=NONE: no gh call, with -R or without; TRACKER_REPO is empty in project.conf, so ask which repo the issues live on"; fi
}
# /sweep goes on without the working docs, so its instruction differs.
if [[ "$skill" == sweep ]]; then
    then_noenv="No working docs can be read here: sweep the conversation alone and say so once."
    then_stop="No working docs can be read here: sweep the conversation alone and say so once; never cd on your own."
else
    then_noenv="Nothing can be resolved without env.sh: stop, report this line and make no change and no gh call."
    then_stop="Report this line and ask; never cd on your own."
fi
stop() { echo "$1"; echo "$2"; [[ "$guard" == no ]] || exit 1; }
lite_verdict() {
    [[ "$guard" == no && ( "$skill" == save || "$skill" == load ) ]] || return 0
    # lib_path comes from env-lib.sh, which shellcheck does not follow here.
    # shellcheck source=../hooks/lib.sh disable=SC2154
    . "$lib_path"
    # A project's own copy of the hooks may lack lite_dir.
    declare -F lite_dir >/dev/null || return 0
    local d rc f
    d="$(lite_dir)"; rc=$?
    if ((rc == 2)); then stop "STOP: no light-mode handoff at $(tool_path "$PWD"): the home folder and a filesystem root are not one project's folder" "$then_stop"; exit 0; fi
    ((rc == 0)) || return 0
    f="$(tool_path "$d")/.claude-handoff.md"
    echo "LITE: file=$f"
    echo "No project setup serves this folder: this one file is the whole save; no other doc, commit, push or gh call."
    echo "== .claude-handoff.md"
    if [[ -f "$f" ]]; then echo "modified: $(date -r "$f" '+%Y-%m-%d %H:%M' 2>/dev/null || echo unknown)"; tr -d '\r' <"$f"
    else echo "nothing saved here"; fi
    exit 0
}
# The folder light mode would save in is the one a project set-up takes, with the same refusals.
setup_line() {
    [[ "$guard" == no && "$skill" == start ]] || return 0
    # shellcheck source=../hooks/lib.sh disable=SC2154
    . "$lib_path"
    local refuse d rc reason
    refuse="$(dirname "${BASH_SOURCE[0]}")/setup_refuse.sh"
    declare -F lite_dir >/dev/null && [[ -f "$refuse" ]] || return 0
    # shellcheck source=setup_refuse.sh
    . "$refuse"
    d="$(lite_dir)"; rc=$?
    ((rc == 2)) && d="$(canon_dir "$PWD")"
    ((rc == 0 || rc == 2)) || return 0
    if reason="$(setup_refusal "$d")"; then echo "SETUP: refused: $reason"; else echo "SETUP: $(tool_path "$d")"; fi
}
if [[ -z "$env_path" ]]; then stop "$(env_noenv_line)" "$then_noenv"
elif [[ -z "$CLAUDE_DIR" ]]; then lite_verdict; stop "STOP: no .claude/ above $(tool_path "$PWD")" "$then_stop"; setup_line
elif [[ "$PEOPLE" == shared && -z "$OWNER_DIR" ]]; then stop "STOP: git user.email '$(git config user.email)' is not in work/owners.txt" "$then_stop"
elif [[ ! -d "$CLAUDE_DIR/work" ]]; then lite_verdict; stop "STOP: $(tool_path "$CLAUDE_DIR") has no work/: a family root, not a project. cd into a project (one with its own .claude/work/), or set up a new project with its own .claude/work/" "$then_stop"; setup_line
elif [[ -z "$WORK_CURRENT" ]]; then stop "STOP: cd into one of: $SUB_REPOS" "$then_stop"
elif [[ "$guard" == yes ]]; then repo_none_line; exit 0
else
    repo=""; [[ "$TRACKER_CLI" == gh ]] && repo=" repo=${TRACKER_REPO:-NONE (cd into a sub-repo with an origin before any gh call)}"
    echo "docs=$(tool_path "$CLAUDE_DIR") project=$(tool_path "$PROJECT_DIR") current=$WORK_CURRENT parked=$WORK_PARKED issues=$ISSUES tracker=$TRACKER_CLI$repo merge=$MERGE"
    repo_none_line
fi
if [[ -n "${CLAUDE_DIR:-}" && -f "$CLAUDE_DIR/local/$skill.md" ]]; then echo "--- local/$skill.md (wins over this file) ---"; cat "$CLAUDE_DIR/local/$skill.md"; fi
exit 0
