#!/usr/bin/env bash
# Hooks rely on Git Bash converting /c/... arguments for native git and python; a session launched with
# MSYS_NO_PATHCONV set would inherit it and break every git -C call.
unset MSYS_NO_PATHCONV MSYS2_ARG_CONV_EXCL
# Shared helpers for every hook, check and bin/ script. Source it; do not run it.
#
#     . "$(dirname "${BASH_SOURCE[0]}")/lib.sh"      # from a hook beside it (global or a project copy)
#     . "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/lib.sh"   # from a project's bin/ script
#     . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"       # from a skill script: the same values, as shell variables
#
# Resolution contract:
#   * The project is found from the LOGICAL working directory handed in by the caller, never from
#     this file's own location (which may be ~/.claude/hooks) and never with `git rev-parse` inside
#     a .claude/ directory (it is its own repository).
#   * Inside a linked git worktree, the project is the MAIN checkout's, so a worktree under
#     any worktree root, a sub-repo project's worktree folder included, resolves without any links.
#   * $HOME/.claude is the global folder, never a project's .claude, so the walk passes over it.
#   * ${CLAUDE_PROJECT_DIR} is only a fallback when the walk finds nothing.
#   * On Windows every path comes back in one spelling (MSYS's mount table), so /c/Users/x/AppData/Local/Temp
#     and the /tmp that git reports for it compare equal.
# Every function degrades to a usable default: a hook that dies takes the session start with it.
# `die` and `require_owner` are for bin/ scripts only.

# --- platform
# Hooks run on every Bash call, and on Windows starting a process is slow, so the helpers below
# use bash builtins (no cygpath, basename or dirname).

# On Windows, python3/python can be Store aliases that exit non-zero; probe rather than assume.
find_python() {
    local c cands="python3 python py"
    is_windows && cands="py python3 python"     # the py launcher starts faster than the alias
    for c in $cands; do
        "$c" -c 'import sys' >/dev/null 2>&1 && { echo "$c"; return 0; }
    done
    return 1
}

is_windows() { [[ "${OSTYPE:-}" == msys* || "${OSTYPE:-}" == cygwin* || -n "${MSYSTEM:-}" ]]; }

# --- the config repo: the clone the skills pull, read and commit to
# config_dir is CLAUDE_CONFIG_DIR when that is a config repo (a test fixture, a copy of the repo), else
# the clone this file resolves into physically, when this file was reached through the config dir's
# own hooks/: an install whose hooks/ links into the clone finds it. A copied hooks folder (a
# project's own copy, a config copy) resolves to its own parent, which is no config repo, so
# config_dir is empty there; traps_config_dir and CLAUDE_REPO fall back to the installed repo.
os_name() {
    if is_windows; then echo windows
    elif [[ "$(uname -s 2>/dev/null)" == Darwin ]]; then echo macos
    else echo linux; fi
}
_is_config_repo() { [[ -n "$1" && -f "$1/install.sh" && -f "$1/project.conf.example" ]]; }
config_dir() {
    local d="${CLAUDE_CONFIG_DIR:-}" h
    _is_config_repo "$d" && { printf '%s\n' "$d"; return 0; }
    # Git Bash resolves the .. of a C:/ or C:\ path before the link, and -ef fails on a C:\ path, so
    # both paths are taken in the /c/ form.
    _drive_posix "$d"; d="$_P"
    _drive_posix "${BASH_SOURCE[0]}"; h="${_P%/*}"
    [[ "$h" != "$_P" ]] || h=.
    # Under CLAUDE_CONFIG_DIR only that dir's own hooks/ may name a clone: hooks reached any other way
    # (~/.claude/hooks, a checkout under test) belong to another config, whose traps must stay untouched.
    [[ -z "$d" || "$h" -ef "$d/hooks" ]] || return 1
    _is_config_repo "$h/.." || return 1
    (cd -P "$h/.." 2>/dev/null && pwd -P)
}
# traps_config_dir: config_dir, else the config repo the config dir's hooks/
# (${CLAUDE_CONFIG_DIR:-~/.claude}/hooks) links into, so a project's own copy of the hooks reads the
# installed traps. A config dir whose hooks/ is copied resolves to itself, which config_dir already
# found to be no config repo, so a config copy never writes the real repo's traps, even where
# ~/.claude/hooks links into it.
traps_config_dir() {
    config_dir && return 0
    # The file tests resolve hooks/.. through the link, so no subshell starts where there is no repo;
    # in the /c/ form, as config_dir explains.
    _drive_posix "${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"
    local h="$_P/hooks/.."
    _is_config_repo "$h" || return 1
    (cd -P "$h" 2>/dev/null && pwd -P)
}
global_traps_file() { local d; d="$(traps_config_dir)" && [[ -f "$d/traps.md" ]] && printf '%s\n' "$d/traps.md"; }
# _traps_private <config repo>: sets _TP to the private traps file, existing or not. A clone that
# holds a private/ folder keeps it there, where the commit is the user's if git tracks the folder; any
# other clone keeps it in the config dir, outside the clone, so a user's own entries never block an
# update.
_traps_private() {
    if [[ -d "$1/private" ]]; then _TP="$1/private/traps.md"
    else _TP="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}/traps.local.md"; fi
}
# global_traps_scan: the public traps.md, then the private file, read as one list; a missing file is
# skipped. Sets GT_REPO to the config repo, GT_FILES to the files read and, per entry in that order,
# GT_FILE, GT_LINE (in its file), GT_TITLE (the `### ` line) and GT_HERE (1 where its `Applies:`
# names this OS or `all`).
# Returns 1 with no config repo. Builtins only: the session brief runs it at every start.
global_traps_scan() {
    local d f l os i t lines
    GT_FILES=() GT_FILE=() GT_LINE=() GT_TITLE=() GT_HERE=()
    GT_REPO="$(traps_config_dir)" || return 1
    d="$GT_REPO"
    if is_windows; then os=windows; else os="$(os_name)"; fi
    _traps_private "$d"
    for f in "$d/traps.md" "$_TP"; do
        [[ -f "$f" ]] || continue
        GT_FILES+=("$f")
        mapfile -t lines < "$f"
        t=-1
        for i in "${!lines[@]}"; do
            l="${lines[i]%$'\r'}"
            if [[ "$l" == '### '* ]]; then
                t=-1
                # The template entry's heading opens `### <`.
                [[ "$l" == '### '[!\<]* ]] || continue
                t=${#GT_TITLE[@]}
                GT_FILE+=("$f") GT_LINE+=("$((i + 1))") GT_TITLE+=("$l") GT_HERE+=(0)
            elif ((t >= 0)) && [[ "$l" == '- Applies:'* && ( " $l " == *" all "* || " $l " == *" $os "* ) ]]; then
                GT_HERE[t]=1
            fi
        done
    done
}

# ff_only <repo> <branch> <label> [nofetch]: fetch and fast-forward <branch> when it is checked out
# and behind; with nofetch, against the origin/<branch> the last fetch left. Only ever `merge
# --ff-only`; never merges, rebases or discards. Silent when up to date or when the origin is
# unreachable; one line otherwise. Only pull_main.sh calls ff_only.
ff_only() {
    local repo="$1" br="$2" label="$3" here there
    [[ "${4:-}" == nofetch ]] || git -C "$repo" fetch origin "$br" --quiet 2>/dev/null || return 0
    here="$(git -C "$repo" rev-parse HEAD 2>/dev/null)"
    there="$(git -C "$repo" rev-parse "origin/$br" 2>/dev/null)"
    [[ -n "$here" && -n "$there" && "$here" != "$there" ]] || return 0
    if git -C "$repo" merge-base --is-ancestor HEAD "origin/$br" 2>/dev/null; then
        if git -C "$repo" merge --ff-only "origin/$br" --quiet >/dev/null 2>&1; then
            echo "pull_main: $label fast-forwarded to $(git -C "$repo" rev-parse --short HEAD)"
        else
            echo "pull_main: $label is behind origin/$br but the fast-forward failed (local changes in the way); pull by hand"
        fi
    else
        echo "pull_main: $label has commits origin/$br doesn't; left untouched, push or resolve by hand"
    fi
}

_base()   { local p="${1%/}"; printf '%s\n' "${p##*/}"; }
_parent() { local p="${1%/}"; [[ -n "$p" ]] || { echo /; return; }; [[ "$p" == */* ]] || { echo .; return; }; p="${p%/*}"; printf '%s\n' "${p:-/}"; }

# _win_form <path>: sets _W to a form `cd` maps through MSYS's mount table (C:/Users/x/AppData/Local/
# Temp -> /tmp), so one directory has one spelling. Elsewhere _W is the path unchanged.
_win_form() {
    _W="$1"
    is_windows || return 0
    _W="${_W//\\//}"
    if [[ "$_W" =~ ^/([a-zA-Z])(/.*)?$ ]]; then _W="${BASH_REMATCH[1]^}:${BASH_REMATCH[2]:-/}"; fi
}
canon_dir() { ( _win_form "$1"; cd -- "$_W" 2>/dev/null && pwd ); }       # logical, one spelling
phys_dir()  { ( _win_form "$1"; cd -- "$_W" 2>/dev/null && pwd -P ); }    # symlinks resolved

# _drive_posix <path>: sets _P to C:\x or C:/x as /c/x (string only; `cd` would also apply mounts).
_drive_posix() {
    _P="${1//\\//}"
    if is_windows && [[ "$_P" == [A-Za-z]:* ]]; then local d="${_P:0:1}"; _P="/${d,,}${_P:2}"; fi
}
# _is_global <dir>: <dir> is $HOME/.claude (the global folder is never a project's .claude).
_is_global() { [[ -d "$HOME/.claude" && "$1" -ef "$HOME/.claude" ]]; }

# to_posix <path>: a hook payload's cwd arrives as C:\Users\...; bash and git -C want /c/Users/...
to_posix() {
    [[ -n "$1" ]] || return 0
    if [[ "$1" == [A-Za-z]:* || "$1" == *\\* ]]; then
        _drive_posix "$1"
        [[ -d "$_P" ]] && { canon_dir "$_P"; return 0; }
        printf '%s\n' "$_P"; return 0
    fi
    printf '%s\n' "$1"
}

# link <target> <linkname>: a real symlink everywhere; on Windows a native one (no admin needed).
link() {
    if is_windows; then MSYS=winsymlinks:nativestrict ln -s "$1" "$2"; else ln -s "$1" "$2"; fi
}

# CLAUDE_REPO: the config repo the skills read and write (add-skill, where it exists, commits to it),
# found as the traps are: a session pointed at a copy of the config repo (CLAUDE_CONFIG_DIR) writes to
# the copy, never the real one; an install made only under CLAUDE_CONFIG_DIR names the clone its hooks/
# links into; "" where the config dir's hooks/ is copied or missing.
CLAUDE_REPO="$(traps_config_dir)" || CLAUDE_REPO=""
export CLAUDE_REPO

# --- resolution
# claude_resolve [dir]: sets and exports
#   CLAUDE_DIR    the .claude/ directory serving <dir> ("" when none)
#   PROJECT_DIR   its parent, by the LOGICAL path (so multi/RepoA/.claude -> RepoA)
#   CHECKOUT_DIR  the main checkout containing <dir>, "" outside git; a worktree maps to its main checkout
# Returns 1 when no .claude/ is found. _LIB_RESOLVED then tells load_conf and resolve_owner that the
# empty CLAUDE_DIR is an answer; it is never exported, so a child process resolves for itself.
claude_resolve() {
    local start="${1:-$PWD}" dir common="" main="" toplevel="" out parent
    CLAUDE_DIR=""; PROJECT_DIR=""; CHECKOUT_DIR=""; _LIB_RESOLVED=1
    start="$(to_posix "$start")"
    [[ -d "$start" ]] || start="$PWD"
    start="$(canon_dir "$start")" || { export CLAUDE_DIR PROJECT_DIR CHECKOUT_DIR; return 1; }

    # A linked worktree has no .claude of its own: start the walk from the main checkout instead.
    if out="$(git -C "$start" rev-parse --git-common-dir --show-toplevel 2>/dev/null)"; then
        { IFS= read -r common; IFS= read -r toplevel; } <<<"$out"
        if [[ "$common" == ".git" ]]; then
            main="$start"                                   # at the toplevel of an ordinary checkout
        else
            _drive_posix "$common"; common="$_P"
            [[ "$common" = /* ]] || common="$start/$common"
            main="$(canon_dir "$(_parent "$common")")"
        fi
        _drive_posix "$toplevel"; toplevel="$_P"
        # The common dir's parent is the toplevel in an ordinary checkout; else this is a linked
        # worktree. -ef compares physically: inside a symlinked .claude, git reports the target.
        if [[ -n "$main" && -n "$toplevel" && ! "$main" -ef "$toplevel" ]]; then
            start="$main"
        fi
        CHECKOUT_DIR="${main:-$toplevel}"
    fi

    dir="$start"
    while :; do
        if [[ "${dir##*/}" == ".claude" && -d "$dir" ]] && ! _is_global "$dir"; then
            CLAUDE_DIR="$dir"; break
        fi
        if [[ -d "${dir%/}/.claude" ]] && ! _is_global "${dir%/}/.claude"; then
            CLAUDE_DIR="${dir%/}/.claude"; break
        fi
        parent="${dir%/*}"; parent="${parent:-/}"
        [[ "$parent" == "$dir" ]] && break
        dir="$parent"
    done

    if [[ -z "$CLAUDE_DIR" && -n "${CLAUDE_PROJECT_DIR:-}" ]]; then
        local fb; fb="$(to_posix "$CLAUDE_PROJECT_DIR")/.claude"
        if [[ -d "$fb" ]] && ! _is_global "$fb"; then CLAUDE_DIR="$(canon_dir "$fb")"; fi
    fi
    [[ -n "$CLAUDE_DIR" ]] || { export CLAUDE_DIR PROJECT_DIR CHECKOUT_DIR; return 1; }
    PROJECT_DIR="${CLAUDE_DIR%/*}"; PROJECT_DIR="${PROJECT_DIR:-/}"
    export CLAUDE_DIR PROJECT_DIR CHECKOUT_DIR
    return 0
}

# lite_dir: after claude_resolve, prints the folder whose .claude-handoff.md serves $PWD. Returns 1
# when a project setup serves $PWD or $PWD is a family root, 2 at the home folder or a filesystem root.
_lite_refused() { [[ -z "${1%/}" || "$1" -ef "$HOME" ]] || { is_windows && [[ "${1%/}" =~ ^(/[A-Za-z]|[A-Za-z]:)$ ]]; }; }
# Claude Code leaves a bare .claude/settings.local.json in any folder, so only project.conf marks a family root.
_lite_family() { [[ -n "${CLAUDE_DIR:-}" && -f "$CLAUDE_DIR/project.conf" ]]; }
_lite_below_family() {
    local d="$1" p
    _lite_family || return 0
    while [[ ! "$d" -ef "$CLAUDE_DIR" ]]; do
        p="${d%/}"; p="${p%/*}"; p="${p:-/}"
        [[ "$p" != "$d" ]] || return 1
        [[ "$p" -ef "$PROJECT_DIR" ]] && return 0
        d="$p"
    done
    return 1
}
lite_dir() {
    local here d
    here="$(canon_dir "$PWD")" || return 1
    # A DOCS_REPO_URL with no work/ is a partial docs clone of a real project, not a family root.
    [[ -z "${CLAUDE_DIR:-}" || ( ! -d "$CLAUDE_DIR/work" && -z "${DOCS_REPO_URL:-}" ) ]] || return 1
    _lite_family && [[ "$here" -ef "$PROJECT_DIR" ]] && return 1
    _lite_refused "$here" && return 2
    # A checkout that is the home folder, or holds the family root, is too wide to name this folder.
    for d in "${CHECKOUT_DIR:-}" "$here"; do
        [[ -n "$d" ]] && ! _lite_refused "$d" && _lite_below_family "$d" && { printf '%s\n' "$d"; return 0; }
    done
    return 1
}
# lite_brief: the session-start line for a saved light-mode handoff; silent otherwise, always 0.
lite_brief() {
    local d
    d="$(lite_dir)" && [[ -f "$d/.claude-handoff.md" ]] || return 0
    # Claude's file tools cannot open a /tmp/... path on Windows.
    command -v cygpath >/dev/null 2>&1 && d="$(cygpath -m "$d")"
    echo "Light-mode handoff saved in $d/.claude-handoff.md: run /load to resume."
    return 0
}

# claude_paths [dir]: claude_resolve under the name a project's bin/ scripts call. Same resolution, from $PWD (never from this file's path).
claude_paths() { claude_resolve "${1:-$PWD}"; }

# is_managed: a project.conf exists in the resolved .claude (BLOCK_MAIN and friends apply only here).
is_managed() { [[ -n "${CLAUDE_DIR:-}" && -f "$CLAUDE_DIR/project.conf" ]]; }

# origin_slug <dir>: owner/repo from the checkout's origin URL (https or ssh), "" when none.
origin_slug() {
    local url
    url="$(git -C "$1" remote get-url origin 2>/dev/null)" || return 0
    url="${url%/}"; url="${url%.git}"
    [[ "$url" =~ [:/]([^/:]+/[^/:]+)$ ]] && printf '%s\n' "${BASH_REMATCH[1]}"
}

# sub_root: the directory holding a SUB_REPOS project's checkouts, i.e. the physical parent
# of .claude; from RepoA/.claude -> ../.claude the logical parent would be RepoA.
sub_root() { local p; p="$(phys_dir "$CLAUDE_DIR")" && _parent "$p"; }

# --- project.conf
# _conf_value <text after KEY=>: sets _V to the shell word that text opens, its quotes removed and
# nothing expanded: '...' is literal, "..." drops the backslash before $ ` " \, a bare backslash
# escapes the next character, and the word ends at the first unquoted blank. Fails on an open quote.
_conf_value() {
    local r="$1" s out
    _V=""
    while [[ -n "$r" && "$r" != [[:space:]]* ]]; do
        if [[ "$r" =~ ^\'([^\']*)\'(.*)$ ]]; then
            _V+="${BASH_REMATCH[1]}"; r="${BASH_REMATCH[2]}"
        elif [[ "$r" =~ ^\"(([^\"\\]|\\.)*)\"(.*)$ ]]; then
            s="${BASH_REMATCH[1]}"; r="${BASH_REMATCH[3]}"; out=""
            while [[ "$s" == *\\* ]]; do
                out+="${s%%\\*}"; s="${s#*\\}"
                case "${s:0:1}" in
                    \$|\`|\"|\\) out+="${s:0:1}" ;;
                    *) out+="\\${s:0:1}" ;;
                esac
                s="${s:1}"
            done
            _V+="$out$s"
        elif [[ "$r" =~ ^\\(.)(.*)$ ]]; then
            _V+="${BASH_REMATCH[1]}"; r="${BASH_REMATCH[2]}"
        elif [[ "$r" =~ ^([^[:space:]\'\"\\]+)(.*)$ ]]; then
            _V+="${BASH_REMATCH[1]}"; r="${BASH_REMATCH[2]}"
        else
            return 1
        fi
    done
}

# worktrees_machine_root: sets _WR to the machine's worktree root as an absolute path, and
# _WR_LINE to the first line of <config dir>/worktrees-root as /setup saved it, CR and trailing
# blanks dropped. _WR is "" when the file is missing or that line is not an absolute or ~/ path.
# Builtins only: every session start and every guarded command loads the conf.
worktrees_machine_root() {
    local f="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/worktrees-root"
    _WR="" _WR_LINE=""
    [[ -f "$f" ]] || return 0
    IFS= read -r _WR_LINE < "$f" || true
    _WR_LINE="${_WR_LINE%$'\r'}"; _WR_LINE="${_WR_LINE%"${_WR_LINE##*[![:blank:]]}"}"
    _WR="$_WR_LINE"
    # No pattern substitution: its replacement would read an & in the home folder's name as the match.
    [[ "$_WR" != '~/'* ]] || _WR="$HOME/${_WR#\~/}"
    _WR="${_WR%/}"
    [[ "$_WR" == /* || "$_WR" == [A-Za-z]:* ]] || _WR=""
}

# Each default below is what a missing key or project.conf takes. project.conf is read, never run: each `KEY=value` line for
# a key set below takes its value as _conf_value reads it, so a `$` or a backquote stays text and
# nothing in the file executes (a repo a command merely names may ship one). Other lines and keys
# are ignored. Every value here is exported so a project's bin/ scripts and skills see the same
# names. Also derives:
#   MANAGED       yes | no (project.conf present)
#   REPO          with SUB_REPOS: basename of CHECKOUT_DIR when it is one of them; "" at the root,
#                 inside .claude, or without SUB_REPOS
#   TRACKER_REPO  the configured value; empty + SUB_REPOS + REPO -> REPO's origin as owner/repo
load_conf() {
    [[ -n "${CLAUDE_DIR:-}" || -n "${_LIB_RESOLVED:-}" ]] || claude_resolve "${1:-$PWD}" || true
    PEOPLE="solo"; MACHINES="single"; SUB_REPOS=""; WORK_PER_REPO="no"
    ISSUES="required"; TRACKER_CLI="none"; TRACKER_REPO=""; TRACKER_FIRST="no"
    MERGE="local"; BRANCH_PATTERN="<n>-<slug>"; WORKTREES=""
    BLOCK_MAIN="yes"; PUSH_WARN="ask"
    TEST_CMD=""; BUILD_CMD=""; LINT_CMD=""; FMT_CMD=""
    DOCS_REPO_URL=""; DOCS_REPO_NAME=".claude"; DOCS_BRANCH="main"; HOST="github"
    NEEDS_RULING_LABEL="needs-ruling"; KIND_LABELS="bug enhancement task investigation"; LABELS_DERIVED="no"
    PROJECT_NAME="${PROJECT_DIR:-$PWD}"; PROJECT_NAME="${PROJECT_NAME%/}"; PROJECT_NAME="${PROJECT_NAME##*/}"
    MANAGED="no"
    local keys=" PEOPLE MACHINES SUB_REPOS WORK_PER_REPO ISSUES TRACKER_CLI TRACKER_REPO TRACKER_FIRST MERGE
        BRANCH_PATTERN WORKTREES BLOCK_MAIN PUSH_WARN TEST_CMD BUILD_CMD LINT_CMD FMT_CMD DOCS_REPO_URL
        DOCS_REPO_NAME DOCS_BRANCH HOST NEEDS_RULING_LABEL KIND_LABELS LABELS_DERIVED " line key
    if [[ -n "${CLAUDE_DIR:-}" && -f "$CLAUDE_DIR/project.conf" ]]; then
        MANAGED="yes"
        # The CR goes first: a CRLF file (core.autocrlf, a Windows editor) would end every value in one.
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line%$'\r'}"
            [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?([A-Z_][A-Z0-9_]*)=(.*)$ ]] || continue
            key="${BASH_REMATCH[2]}"
            [[ "$keys" == *[[:space:]]"$key"[[:space:]]* ]] || continue
            _conf_value "${BASH_REMATCH[3]}" && printf -v "$key" '%s' "$_V"
        done < "$CLAUDE_DIR/project.conf"
    fi

    # WORKTREES_ROOT: WORKTREES as an absolute path. Empty -> one folder per project under the
    # machine's root (worktrees_machine_root), and with none ../<project>-worktrees, which needs
    # nothing of the home folder's layout; relative -> from the folder holding the sub-repos
    # (SUB_REPOS: `_wt` is <root>/_wt) or else from the project dir (../<project>-worktrees is a
    # sibling of the checkout). With no .claude the project dir is the checkout's top, never a
    # subfolder the session is in: a root made from there would sit inside the checkout.
    local wt="$WORKTREES" wb="${PROJECT_DIR:-${CHECKOUT_DIR:-$PWD}}" wn
    wn="${wb%/}"; wn="${wn##*/}"
    if [[ -z "$wt" ]]; then
        worktrees_machine_root
        if [[ -n "$_WR" ]]; then wt="$_WR/$wn"; else wt="../$wn-worktrees"; fi
    fi
    case "$wt" in
        /*|[A-Za-z]:*) _drive_posix "$wt"; WORKTREES_ROOT="$_P" ;;
        *)            if [[ -n "$SUB_REPOS" && -n "${CLAUDE_DIR:-}" ]]; then WORKTREES_ROOT="$(sub_root)/$wt"
                      else WORKTREES_ROOT="$wb/$wt"; fi ;;
    esac
    _normpath "$WORKTREES_ROOT"; WORKTREES_ROOT="$_N"

    REPO=""
    if [[ -n "$SUB_REPOS" && -n "${CHECKOUT_DIR:-}" ]]; then
        local r base="${CHECKOUT_DIR%/}"; base="${base##*/}"
        for r in $SUB_REPOS; do [[ "$r" == "$base" ]] && REPO="$r"; done
    fi
    if [[ -z "$TRACKER_REPO" && -n "$REPO" ]]; then
        TRACKER_REPO="$(origin_slug "$CHECKOUT_DIR")"
    fi

    export PEOPLE MACHINES SUB_REPOS WORK_PER_REPO ISSUES TRACKER_CLI TRACKER_REPO TRACKER_FIRST \
           MERGE BRANCH_PATTERN WORKTREES BLOCK_MAIN PUSH_WARN TEST_CMD BUILD_CMD LINT_CMD FMT_CMD \
           DOCS_REPO_URL DOCS_REPO_NAME DOCS_BRANCH HOST NEEDS_RULING_LABEL KIND_LABELS LABELS_DERIVED \
           PROJECT_NAME MANAGED REPO WORKTREES_ROOT
}

# _normpath <absolute path>: sets _N with `.` and `..` collapsed (string only; the path may not exist).
_normpath() {
    local part out=() parts
    IFS=/ read -ra parts <<<"$1"
    for part in "${parts[@]}"; do
        case "$part" in
            ""|.) ;;
            ..) [[ ${#out[@]} -gt 0 ]] && unset 'out[${#out[@]}-1]' ;;
            *)  out+=("$part") ;;
        esac
    done
    local IFS=/
    _N="/${out[*]}"
}

is_shared()        { [[ "${PEOPLE:-solo}" == "shared" ]]; }
is_multi_machine() { [[ "${MACHINES:-single}" == "multi" ]]; }
is_tracker_first() { [[ "${TRACKER_FIRST:-no}" == "yes" ]]; }
is_per_repo()      { [[ -n "${SUB_REPOS:-}" && "${WORK_PER_REPO:-no}" == "yes" ]]; }

# The command to hand someone whose .claude/ is missing pieces. Names the file to read rather than
# inventing a URL: a wrong clone command is worse than none.
clone_hint() {
    if [[ -n "${DOCS_REPO_URL:-}" ]]; then
        echo "git clone $DOCS_REPO_URL .claude"
    else
        echo "see .claude/project.conf (DOCS_REPO_URL) for this project's working-docs repo"
    fi
}

# --- owners and work dirs
# work/owners.txt (PEOPLE=shared): one line per address, `<email> <dir> <display name>`; the FIRST
# line for a <dir> is canonical (its email and name are the owner's identity), later lines with the
# same <dir> are aliases that only resolve to it; `#` starts a comment.
#
# resolve_owner sets and exports
#   GIT_EMAIL     git user.email as looked up (the code checkout's config, else the .claude repo's)
#   OWNER_DIR OWNER_NAME OWNER_EMAIL   the owner's dir, canonical name and email; "" unless shared+known
#   WORK_CURRENT WORK_PARKED           relative to CLAUDE_DIR: work[/<owner>][/<repo>]/{current,parked};
#                                      "" when the owner is unknown or a per-repo project has no REPO
_owners_awk='
    { sub(/[[:space:]]+#.*$/, ""); sub(/^[[:space:]]*#.*$/, ""); gsub(/\t/, " "); sub(/^ +/, "") }
    $0 == "" { next }
'
resolve_owner() {
    [[ -n "${CLAUDE_DIR:-}" || -n "${_LIB_RESOLVED:-}" ]] || claude_resolve "$PWD" || true
    [[ -n "${PEOPLE:-}" ]] || load_conf

    GIT_EMAIL="$(git -C "${PROJECT_DIR:-$PWD}" config user.email 2>/dev/null)" \
        || GIT_EMAIL="$(git -C "${CLAUDE_DIR:-$PWD}" config user.email 2>/dev/null)" || GIT_EMAIL=""
    OWNER_DIR=""; OWNER_NAME=""; OWNER_EMAIL=""

    local table="${CLAUDE_DIR:-}/work/owners.txt" line
    if is_shared && [[ -n "${CLAUDE_DIR:-}" && -f "$table" && -n "$GIT_EMAIL" ]]; then
        line="$(tr -d '\r' < "$table" | awk -v e="$GIT_EMAIL" "$_owners_awk"'
            {
                dir = $2
                if (dir == "") next
                if (!(dir in canon)) {
                    canon[dir] = $1; name = ""
                    for (i = 3; i <= NF; i++) name = name (i > 3 ? " " : "") $i
                    cname[dir] = name
                }
                if (hit == "" && tolower($1) == tolower(e)) hit = dir
            }
            END { if (hit != "") printf "%s\t%s\t%s\n", hit, canon[hit], cname[hit] }')"
        if [[ -n "$line" ]]; then
            IFS=$'\t' read -r OWNER_DIR OWNER_EMAIL OWNER_NAME <<<"$line"
        fi
    fi

    local base="work"
    if is_shared; then
        [[ -n "$OWNER_DIR" ]] && base="$base/$OWNER_DIR" || base=""
    fi
    if [[ -n "$base" ]] && is_per_repo; then
        [[ -n "${REPO:-}" ]] && base="$base/$REPO" || base=""
    fi
    WORK_CURRENT="${base:+$base/current}"
    WORK_PARKED="${base:+$base/parked}"
    export GIT_EMAIL OWNER_DIR OWNER_NAME OWNER_EMAIL WORK_CURRENT WORK_PARKED
}

# work_base_for <repo>: work[/<owner>]/<repo> for a SUB_REPOS project (the root brief walks them all).
work_base_for() {
    local base="work"
    is_shared && { [[ -n "${OWNER_DIR:-}" ]] || return 1; base="$base/$OWNER_DIR"; }
    printf '%s/%s\n' "$base" "$1"
}

# Every person in the table but the current one, as "dir<TAB>name" lines (name = dir when the
# canonical line has none). Reports other owners' work without hardcoding how many people there are.
other_owners() {
    [[ -n "${CLAUDE_DIR:-}" ]] || claude_resolve "$PWD" || return 0
    is_shared || return 0
    local table="$CLAUDE_DIR/work/owners.txt"
    [[ -f "$table" ]] || return 0
    tr -d '\r' < "$table" | awk -v me="${OWNER_DIR:-}" "$_owners_awk"'
        {
            dir = $2
            if (dir == "" || seen[dir]++) next
            if (dir == me) next
            name = ""
            for (i = 3; i <= NF; i++) name = name (i > 3 ? " " : "") $i
            print dir "\t" (name == "" ? dir : name)
        }'
}

# --- helpers for bin/
die() { printf '%s\n' "$*" >&2; exit 1; }

# Stop rather than guess: writing into someone else's work/ directory, or into a per-repo project's
# work/ from its root, is silent and surfaces only later.
require_owner() {
    [[ -n "${CLAUDE_DIR:-}" ]] || die "no .claude directory found from $PWD"
    [[ -n "${WORK_CURRENT+x}" ]] || resolve_owner
    [[ -n "$WORK_CURRENT" ]] && return 0
    if is_shared && [[ -z "${OWNER_DIR:-}" ]]; then
        die "unknown git user.email '${GIT_EMAIL:-unset}': add it to work/owners.txt, never guess"
    fi
    die "no current repo: cd into one of $SUB_REPOS first"
}

# handoff.md's stamp: which machine wrote the save, when, and the CODE repo's HEAD at the time.
# Silent on a single-machine install, where the line carries no information.
machine_stamp() {
    is_multi_machine || return 0
    local host sha
    host="$(hostname -s 2>/dev/null || uname -n 2>/dev/null || echo unknown)"
    sha="$(git -C "${PROJECT_DIR:-$PWD}" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    printf '**Machine:** %s - saved %s - %s\n' "$host" "$(date '+%Y-%m-%d %H:%M')" "$sha"
}

# --- duplicate-hook skip guard
# skip_if_project_hook <hook basename> [dir]
# Exits 0 (skipping the rest of the caller) only when ALL hold:
#   1. the caller runs from the global hooks: ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks, where
#      settings.json runs them from, or $HOME/.claude/hooks (a project copy never skips itself),
#   2. the resolved project has hooks/<basename>,
#   3. the project's .claude/settings.json names that script.
skip_if_project_hook() {
    local name="$1" here cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks"
    here="$(_parent "${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}")"
    # Physical identity of the dirs (as `pwd -P` on both sides, without the processes): ~/.claude/hooks
    # may be a symlink into the config repo, and the caller may be either spelling.
    { [[ -d "$cfg" && "$here" -ef "$cfg" ]] || [[ -d "$HOME/.claude/hooks" && "$here" -ef "$HOME/.claude/hooks" ]]; } || return 0
    [[ -n "${CLAUDE_DIR:-}" ]] || claude_resolve "${2:-$PWD}" || return 0
    [[ "$here" -ef "$CLAUDE_DIR/hooks" ]] && return 0      # CLAUDE_CONFIG_DIR naming the project's own .claude
    [[ -f "$CLAUDE_DIR/hooks/$name" && -f "$CLAUDE_DIR/settings.json" ]] || return 0
    [[ "$(< "$CLAUDE_DIR/settings.json")" == *"hooks/$name"* ]] || return 0
    exit 0
}
