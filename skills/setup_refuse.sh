# shellcheck shell=bash
# The folders a project is never set up in, sourced after hooks/lib.sh and env-lib.sh by
# resolve.sh (start only), start/setup_inspect.sh and start/setup_conf.sh, so every path to a set-up
# refuses the same ones. Call it in a subshell: the served check runs claude_resolve.
#
#     reason="$(setup_refusal <absolute dir>)" && echo "STOP: $reason"
#
# Prints the reason and returns 0 for the home folder or a filesystem root, a folder in a .claude/,
# the machine's worktree root, a folder inside it or holding nothing else, a linked git worktree, a
# family root (a .claude/ with project.conf and no work/, as hooks/lib.sh's _lite_family reads one),
# a project already, a folder a project's .claude/ above serves, and a folder holding a project
# (a .claude/ with project.conf or work/) up to four folders down, as a workspace that keeps its
# packages under ws/src/<pkg>. Returns 1, printing nothing, when the folder may take a set-up.
setup_refusal() {
    local t="$1" tp wr="" e p n=0 only="" common gdir served kid
    tp="$(tool_path "$t")"
    if _lite_refused "$t"; then echo "$tp is the home folder or a filesystem root, never one project's folder"; return 0; fi
    if [[ "/$t/" == */.claude/* ]]; then echo "$tp is inside a .claude/: name the folder that holds it"; return 0; fi
    worktrees_machine_root
    if [[ -n "$_WR" ]]; then _drive_posix "$_WR"; wr="$(canon_dir "$_P" 2>/dev/null)" || wr=""; fi
    if [[ -n "$wr" ]]; then
        # Each folder up from $t is compared with -ef, not as a string: Windows and macOS by default
        # match a path in any letter case, and the shell keeps the case it was typed in. The walk up
        # the physical path of $t's nearest existing folder catches a link into the root, or a new
        # folder below one, whose own path names no folder of the root.
        e="$t"; while [[ ! -d "$e" ]]; do e="$(_parent "$e")"; done
        for p in "$t" "$(phys_dir "$e")"; do
            while [[ -n "$p" ]]; do
                if [[ "$p" -ef "$wr" ]]; then echo "$tp is, or is in, this machine's worktree root $(tool_path "$wr")"; return 0; fi
                [[ "$p" == */* ]] || break
                p="${p%/*}"
            done
        done
        if [[ -d "$t" ]]; then
            for e in "$t"/* "$t"/.[!.]* "$t"/..?*; do
                [[ -e "$e" && "${e##*/}" != .claude ]] || continue
                n=$((n + 1)); [[ "$e" -ef "$wr" ]] && only=yes
            done
            if [[ "$only" == yes && $n -eq 1 ]]; then echo "$tp holds nothing but this machine's worktree root $(tool_path "$wr"): name a project's folder"; return 0; fi
        fi
    fi
    if [[ -d "$t" ]] && common="$(git -C "$t" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" &&
        gdir="$(git -C "$t" rev-parse --path-format=absolute --git-dir 2>/dev/null)" && [[ ! "$common" -ef "$gdir" ]]; then
        _drive_posix "$common"
        echo "$tp is a linked worktree, which no hook reads a .claude/ from: set up its main checkout $(tool_path "$(_parent "$_P")")"; return 0
    fi
    if [[ -f "$t/.claude/project.conf" && ! -d "$t/.claude/work" ]]; then
        echo "$tp is a family root (.claude/project.conf, no work/): set up a project in a folder below it"; return 0
    fi
    e="$t"; while [[ ! -d "$e" ]]; do e="$(_parent "$e")"; done
    served="$(unset CLAUDE_PROJECT_DIR; claude_resolve "$e" >/dev/null 2>&1 && [[ -d "$CLAUDE_DIR/work" ]] && echo "$CLAUDE_DIR")"
    if [[ -n "$served" && "$served" -ef "$t/.claude" ]]; then echo "$tp is a project already: $(tool_path "$served") has work/"; return 0; fi
    if [[ -n "$served" ]]; then
        echo "$(tool_path "$served") already serves $tp: a second .claude/ inside it would split that project; add the folder to it (SUB_REPOS) or name a folder outside it"; return 0
    fi
    [[ -d "$t" ]] || return 1
    kid="$(setup_find "$t" 6 "$wr" \( -path '*/.claude/project.conf' -o -path '*/.claude/work' \) -print -quit)"
    if [[ -n "$kid" ]]; then
        kid="${kid#"$t"/}"; kid="${kid%/.claude/*}"
        echo "$tp holds a project with a .claude/ of its own ($kid): a .claude/ here would sit above it and serve every folder below that has none; set up inside it"; return 0
    fi
    return 1
}

# setup_find <dir> <max depth> <worktree root or ""> <find tests...>: find below <dir>, never into
# node_modules, any .worktrees, the worktree root or <dir>/.claude, and into no .git (or, with
# SETUP_GIT set, no dot-folder but .git itself), so a large tree stays fast.
setup_find() {
    local t="$1" depth="$2" wr="$3" prune
    shift 3
    prune=(-name node_modules -o -name .worktrees -o -path "$t/.claude")
    # Looking for repos, a hidden folder (a .claude/ docs repo among them) is never a project repo;
    # looking for projects, .git hides none.
    if [[ -n "${SETUP_GIT:-}" ]]; then prune+=(-o -name '.*' ! -name .git); else prune+=(-o -name .git); fi
    [[ -z "$wr" ]] || prune+=(-o -path "$wr")
    find "$t" -mindepth 1 -maxdepth "$depth" \( "${prune[@]}" \) -prune -o "$@" 2>/dev/null
}
