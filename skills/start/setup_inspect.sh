#!/usr/bin/env bash
# Step 1 of /start's set-up (setup.md): where the project goes and what is already there. Read-only.
#
#     bash setup_inspect.sh [<path>]     # none: the cwd; a relative path is from the cwd
#
# Prints `target=<dir> exists=<yes|no>`, `family=yes (under <root>; rules.md: yes|no)` when the
# target's parent holds a family root (a .claude/ with project.conf and no work/) or `family=no`,
# `entries: <n>[: <names>]`, `git: none`, `git: root of its own repo` or `git: inside <toplevel>`,
# `.claude: none|empty|<n> entries`, `manifest: <files>|none`, `git user: <name> <email>` (or
# `unset` for either), `example=<project.conf.example>`, then a `--- project.conf.example keys ---`
# line and the example's `KEY=value` lines. `STOP:` lines come first when the set-up must stop: no
# example, or a folder ../setup_refuse.sh refuses. `ASK:` lines follow, for what is asked before going
# on: a target inside a repo but not its root, a code repo that tracks files in .claude/, a folder
# outside git holding git repos up to two folders down, a .claude/ with content. Every path prints as env-lib.sh's
# tool_path spells it, the form the file tools open. Exits 0.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
[[ -n "$env_path" ]] || { l="$(env_noenv_line)"; echo "STOP: ${l#NO ENV: }"; exit 0; }
# lib_path comes from env-lib.sh, which shellcheck does not follow here.
# shellcheck source=../../hooks/lib.sh disable=SC2154
. "$lib_path"

arg="${1:-}"
if [[ -z "$arg" ]]; then t="$PWD"
else t="$(to_posix "$arg")"; [[ "$t" = /* ]] || t="$PWD/$t"; fi
if [[ -d "$t" ]]; then t="$(canon_dir "$t")"; ex=yes
else
    # A missing target keeps its .. unresolved (root/.worktrees/../new), and setup_refusal walking
    # up it would pass through the root: resolve the nearest existing folder, then the missing tail.
    ex=no tail=()
    while [[ ! -d "$t" ]]; do
        while [[ "$t" == ?*/ ]]; do t="${t%/}"; done
        tail=("${t##*/}" ${tail[@]+"${tail[@]}"}); t="$(_parent "$t")"
    done
    t="$(canon_dir "$t")"
    # .. stops at a drive or filesystem root: / on Git Bash is the Git install folder, not a parent.
    for c in ${tail[@]+"${tail[@]}"}; do
        case "$c" in
            ''|.) ;;
            ..) [[ "$t" == / ]] || { is_windows && [[ "$t" =~ ^/[A-Za-z]$ ]]; } || t="$(_parent "$t")" ;;
            *) t="${t%/}/$c" ;;
        esac
    done
fi
parent="$(canon_dir "$(_parent "$t")" 2>/dev/null)" || parent="$(_parent "$t")"

repo="${CLAUDE_REPO:-}"; [[ -n "$repo" && -f "$repo/project.conf.example" ]] || repo="$(cd "$here/../.." && pwd)"
example="$repo/project.conf.example"

stops=() asks=()
fam="family=no"
if [[ -f "$parent/.claude/project.conf" && ! -d "$parent/.claude/work" ]]; then
    fam="family=yes (under $(tool_path "$parent"); rules.md: no)"
    [[ -f "$parent/.claude/rules.md" ]] && fam="family=yes (under $(tool_path "$parent"); rules.md: yes)"
fi
[[ -f "$example" ]] || stops+=("STOP: no $(tool_path "$example"): CLAUDE_REPO is not the config repo")
# shellcheck source=../setup_refuse.sh
. "$here/../setup_refuse.sh"
reason="$(setup_refusal "$t")" && stops+=("STOP: $reason")

entries=0 names="" gitl="git: none" cl=".claude: none" man=""
if [[ "$ex" == yes ]]; then
    for f in "$t"/* "$t"/.[!.]* "$t"/..?*; do [[ -e "$f" || -L "$f" ]] && { entries=$((entries + 1)); names="$names ${f##*/}"; }; done
    if cdup="$(git -C "$t" rev-parse --show-cdup 2>/dev/null)"; then
        if [[ -z "$cdup" ]]; then gitl="git: root of its own repo"
        else top="$(cd "$t/$cdup" && pwd)"; gitl="git: inside $(tool_path "$top")"
            asks+=("ASK: $(tool_path "$t") is inside the repo $(tool_path "$top") but not its root"); fi
        n="$(git -C "$t" ls-files -- .claude | grep -c .)"
        ((n == 0)) || asks+=("ASK: the code repo tracks $n files in $(tool_path "$t/.claude"): a .claude/ repo of its own would take them and its ignore line hide new ones; keep .claude/ in the code repo unless the user chooses otherwise")
    else
        # head ends the find at the ninth repo, so a large tree is not walked to its end for a warning.
        found="$(SETUP_GIT=1 setup_find "$t" 3 "" -name .git -print -prune | head -n 9 | LC_ALL=C sort)" kids="" n=0
        while IFS= read -r f; do
            [[ -n "$f" ]] || continue
            n=$((n + 1)); ((n <= 8)) || { kids="$kids and more"; break; }
            f="${f#"$t"/}"; kids="$kids ${f%/.git}"
        done <<<"$found"
        [[ -z "$kids" ]] || asks+=("ASK: $(tool_path "$t") holds git repos (${kids# }): a .claude/ here serves every one of them; set up inside one, or list them in SUB_REPOS")
    fi
    if [[ -d "$t/.claude" ]]; then
        n=0; for f in "$t"/.claude/* "$t"/.claude/.[!.]*; do [[ -e "$f" ]] && n=$((n + 1)); done
        if ((n == 0)); then cl=".claude: empty"; else cl=".claude: $n entries"; asks+=("ASK: $(tool_path "$t/.claude") already has content"); fi
    fi
    for m in Cargo.toml pyproject.toml setup.py package.json go.mod; do [[ -f "$t/$m" ]] && man="$man $m"; done
fi
# Read where setup_commit.sh reads it: a repo-local identity in the target counts.
gd=.; [[ -d "$t" ]] && gd="$t"
gn="$(git -C "$gd" config user.name)" || gn="unset"; ge="$(git -C "$gd" config user.email)" || ge="unset"

for l in "${stops[@]}"; do echo "$l"; done
for l in "${asks[@]}"; do echo "$l"; done
echo "target=$(tool_path "$t") exists=$ex"
echo "$fam"
if ((entries == 0)); then echo "entries: 0"; elif ((entries <= 20)); then echo "entries: $entries:$names"; else echo "entries: $entries"; fi
echo "$gitl"
echo "$cl"
echo "manifest:${man:- none}"
echo "git user: ${gn:-unset} ${ge:-unset}"
echo "example=$(tool_path "$example")"
if [[ -f "$example" ]]; then
    echo "--- project.conf.example keys ---"
    tr -d '\r' <"$example" | grep -E '^[A-Z_][A-Z0-9_]*=' | sed -E 's/[[:space:]]{2,}/  /g'
fi
exit 0
