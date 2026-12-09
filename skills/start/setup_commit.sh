#!/usr/bin/env bash
# /start's set-up (setup.md steps 3 and 8): the first commits, in the code repo and in its .claude/ docs repo.
#
#     bash setup_commit.sh new <target>                     # git init both, commit everything
#     bash setup_commit.sh retrofit <target> <file>...      # never re-inits the code repo
#     bash setup_commit.sh docs <target>                    # the .claude/ commit alone
#
# new: `git init -b main`, then `committed <sha> Initial commit: <n> files` and, in .claude/,
# `committed <sha> Initial working docs: <n> files`. retrofit: in a folder with no git, first
# `git init -b main` and `committed <sha> Import existing files: <n> files` (everything but the named
# files and what .gitignore ignores); then commits only the named files on a `setup` branch, merges
# it into the current branch with --no-ff and deletes it (`merged setup into <branch>: <sha> Set up
# .claude`), then the .claude/ commit: everything when .claude/ was no repo yet, as above, else only
# the files the set-up writes there (`committed <sha> Set up working docs: <n> files`). Named files
# with no change: `nothing to commit in <target>: the named files hold no change`, then the .claude/
# commit alone. docs: that .claude/ commit only, the code folder untouched.
# `STOP: <reason>` (exit 1) before any change: git user.name or user.email unset, a code repo that
# tracks files in .claude/ (unless NEST=yes), a .gitignore without a `.claude/` line of its own
# (new, docs, and retrofit with no git yet), `new` on a folder that is already a repo, `retrofit`
# inside a repo but not at its root, with staged changes, on a branch with no commit yet, or with a
# `setup` branch already there.
set -uo pipefail
mode="${1:-}" t="${2:-}"; shift 2 2>/dev/null || true
[[ "$mode" == new || "$mode" == retrofit || "$mode" == docs ]] && [[ -n "$t" && -d "$t" ]] ||
    { echo "usage: bash setup_commit.sh new <target> | retrofit <target> <file>... | docs <target>"; exit 2; }
# shellcheck source=../env-lib.sh
env_soft=1 env_locate=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
tp="$(tool_path "$t")"
[[ -d "$t/.claude" ]] || { echo "STOP: $tp/.claude does not exist yet"; exit 1; }
# has_user <dir>: a commit in <dir>'s repo gets a git user.name and user.email. A repo not made yet
# reads no config of a repo around it, so there only the scopes outside a repo count.
has_user() {
    local k
    for k in user.name user.email; do
        if [[ -e "$1/.git" ]]; then git -C "$1" config "$k" >/dev/null || return 1
        # grep -c reads to the end: a grep -q exit would fail the pipeline under pipefail by git's SIGPIPE.
        else [[ "$(git -C "$1" config --show-scope --get-all "$k" 2>/dev/null | grep -cvE $'^(local|worktree)\t')" != 0 ]] || return 1; fi
    done
}
no_user() { echo "STOP: git user.name or user.email is unset: ask for them; never set them globally"; exit 1; }
[[ "$mode" == docs ]] || has_user "$t" || no_user
# A .claude/ repo with no user of its own gets the code repo's, set in its config before its commit.
own_name="" own_email=""
has_user "$t/.claude" || { own_name="$(git -C "$t" config user.name)" && own_email="$(git -C "$t" config user.email)"; } || no_user
count() { git -C "$1" show --name-only --format= HEAD | grep -c .; }
# A commit of everything in the code folder would take the docs too without this line.
ignores_docs() {
    grep -qE '^[[:space:]]*/?\.claude/?[[:space:]]*$' "$t/.gitignore" 2>/dev/null ||
        { echo "STOP: $tp/.gitignore has no .claude/ line: add it (step 6), then run this again"; exit 1; }
}

docs() {
    local d="$t/.claude" msg="Initial working docs" f own=()
    if [[ -d "$d/.git" ]]; then
        # An existing docs repo may hold the user's own uncommitted work: take only what the set-up wrote.
        msg="Set up working docs"
        for f in project.conf CLAUDE.md commands.conf .gitignore work; do [[ -e "$d/$f" ]] && own+=("$f"); done
        ((${#own[@]})) && git -C "$d" add -A -- "${own[@]}"
    else
        git -C "$d" init -q -b main || { echo "STOP: git init in $tp/.claude failed"; exit 1; }
        git -C "$d" add -A
    fi
    if git -C "$d" diff --cached --quiet; then echo "nothing to commit in $tp/.claude"; return; fi
    if [[ -n "$own_name" ]]; then
        git -C "$d" config user.name "$own_name" && git -C "$d" config user.email "$own_email" ||
            { echo "STOP: setting the code repo's git user in $tp/.claude failed"; exit 1; }
    fi
    git -C "$d" commit -q -m "$msg" || { echo "STOP: the commit in $tp/.claude failed"; exit 1; }
    echo "committed $(git -C "$d" rev-parse --short HEAD) $msg: $(count "$d") files"
}

# A .claude/ the code repo tracks would move into a nested repo and new files there go unseen.
# grep -c reads to the end: a grep -q exit would fail the pipeline under pipefail by git's SIGPIPE.
if [[ "${NEST:-}" != yes && "$(git -C "$t" ls-files -- .claude 2>/dev/null | grep -c .)" != 0 ]]; then
    echo "STOP: the code repo tracks files in $tp/.claude: a .claude/ repo of its own would take them and its ignore line hide new ones; keep .claude/ in the code repo, or run again with NEST=yes on the user's explicit choice"; exit 1
fi
[[ "$mode" != docs ]] || { ignores_docs; docs; exit 0; }
if [[ "$mode" == new ]]; then
    [[ ! -e "$t/.git" ]] || { echo "STOP: $tp is already a git repo: run the retrofit"; exit 1; }
    ignores_docs
    git -C "$t" init -q -b main || { echo "STOP: git init in $tp failed"; exit 1; }
    git -C "$t" add -A
    git -C "$t" commit -q -m "Initial commit" || { echo "STOP: the commit in $tp failed"; exit 1; }
    echo "committed $(git -C "$t" rev-parse --short HEAD) Initial commit: $(count "$t") files"
    docs; exit 0
fi

(($#)) || { echo "usage: bash setup_commit.sh retrofit <target> <file>..."; exit 2; }
if [[ ! -e "$t/.git" ]] && ! git -C "$t" rev-parse --git-dir >/dev/null 2>&1; then
    # The folder's own files go in a commit of their own, so the setup commit holds only the setup.
    ignores_docs
    git -C "$t" init -q -b main || { echo "STOP: git init in $tp failed"; exit 1; }
    ex=(); for f in "$@"; do ex+=(":(exclude)$f"); done
    git -C "$t" add -A -- . "${ex[@]}"
    if git -C "$t" diff --cached --quiet; then git -C "$t" commit -q --allow-empty -m "Import existing files"
    else git -C "$t" commit -q -m "Import existing files"; fi || { echo "STOP: the import commit in $tp failed"; exit 1; }
    echo "committed $(git -C "$t" rev-parse --short HEAD) Import existing files: $(count "$t") files"
fi
[[ "$(git -C "$t" rev-parse --show-cdup 2>/dev/null)" == "" && -e "$t/.git" ]] ||
    { echo "STOP: $tp is not the root of a git repo"; exit 1; }
git -C "$t" diff --cached --quiet || { echo "STOP: $tp has staged changes: they would join the setup commit"; exit 1; }
base="$(git -C "$t" symbolic-ref --quiet --short HEAD)" || { echo "STOP: $tp has no branch checked out"; exit 1; }
git -C "$t" rev-parse --verify --quiet HEAD >/dev/null || { echo "STOP: $tp has no commit yet on $base: commit its files first, then run this again"; exit 1; }
! git -C "$t" rev-parse --verify --quiet refs/heads/setup >/dev/null || { echo "STOP: $tp already has a setup branch: merge or delete it, then run this again"; exit 1; }
# git status prints nothing for a mistyped name or a path outside the repo as well: only tracked files count as unchanged.
if [[ -z "$(git -C "$t" status --porcelain -- "$@" 2>/dev/null)" ]] && git -C "$t" ls-files --error-unmatch -- "$@" >/dev/null 2>&1; then
    echo "nothing to commit in $tp: the named files hold no change"; docs; exit 0
fi
git -C "$t" switch -q -c setup || { echo "STOP: could not create the setup branch"; exit 1; }
if ! git -C "$t" add -- "$@" || ! git -C "$t" commit -q -m "Set up .claude"; then
    git -C "$t" reset -q; git -C "$t" switch -q "$base"; git -C "$t" branch -q -D setup
    echo "STOP: the setup commit failed; back on $base, setup deleted"; exit 1
fi
git -C "$t" switch -q "$base" && git -C "$t" merge -q --no-ff --no-edit setup && git -C "$t" branch -q -d setup ||
    { echo "STOP: merging setup into $base failed; see git status in $tp"; exit 1; }
echo "merged setup into $base: $(git -C "$t" rev-parse --short HEAD) Set up .claude"
docs
