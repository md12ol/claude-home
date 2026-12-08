#!/usr/bin/env bash
# Makes a clean throwaway folder, or deletes throwaway paths, judging each by where it really is when
# the script runs: the command guard cannot read where a delete behind a variable or a cd lands, and
# in an agent it refuses such a delete and names this script.
#
#     bash scratch.sh new <scratchpad> <name>    makes <scratchpad>/<name>, new and empty; prints its path
#     bash scratch.sh rm <path>...               deletes the paths
#
# A path is made or deleted only when it is no link itself and its physical place, with the links in
# its parents resolved, lies at least one level inside a throwaway place: a `scratchpad` folder below a
# claude* folder of the temp dir, or a folder mktemp made in the temp dir (tmp.XXXXXXXXXX). The temp
# dir is /tmp, $TMPDIR when set and itself inside /tmp, /var/folders (macOS) or a user's
# AppData/Local/Temp, and on Windows that AppData/Local/Temp; a path is judged by the innermost of
# them that holds it. A path with a .. component is refused. new refuses a name that is empty or
# holds a slash, a colon or .., and a folder that exists; it never deletes. rm passes over a path that
# does not exist, and judges every path before any is deleted. No option widens this.
# Exits 0; or prints `scratch: refused: <path>: <why>` on stderr, makes or deletes nothing and exits 1
# (2 on a usage error).
set -uo pipefail
unset CDPATH

is_windows() { [[ "${OSTYPE:-}" == msys* || "${OSTYPE:-}" == cygwin* || -n "${MSYSTEM:-}" ]]; }
refuse() { printf 'scratch: refused: %s: %s\n' "$1" "$2" >&2; exit 1; }
# physical <dir>: <dir> with every link resolved, as this shell spells it; fails when it cannot be entered.
physical() { (builtin cd -P -- "$1" 2>/dev/null && builtin pwd -P); }

# system_temp <physical dir>: succeeds when the dir is or lies inside a system temp dir, so a caller's
# $TMPDIR can narrow where this deletes but never widen it.
system_temp() {
    local t
    t="$(physical /tmp)" && t="${t%/}" && [[ -n "$t" && ( "$1" == "$t" || "$1" == "$t"/* ) ]] && return 0
    [[ "$1" =~ ^(/private)?/var/folders/ ]] && return 0
    is_windows && [[ "${1,,}" =~ ^/[a-z]/users/[^/]+/appdata/local/temp(/|$) ]]
}

# Windows paths compare without case, so there every path is judged in lower case.
ROOTS=()
for r in /tmp "${TMPDIR:-}"; do
    [[ -n "$r" ]] && r="$(physical "$r")" && r="${r%/}" && system_temp "$r" || continue
    is_windows && r="${r,,}"
    [[ -n "$r" ]] && ROOTS+=("$r")
done

# judge <argument> <physical path>: returns when the path lies inside a throwaway place, else refuses.
judge() {
    local arg="$1" p="$2" r root="" rel
    is_windows && p="${p,,}"
    local roots=(${ROOTS[@]+"${ROOTS[@]}"})
    # Git Bash spells the user's temp folder /tmp or by its drive path, whichever the caller wrote.
    if is_windows && [[ "$p" =~ ^(/[a-z]/users/[^/]+/appdata/local/temp)(/|$) ]]; then roots+=("${BASH_REMATCH[1]}"); fi
    for r in ${roots[@]+"${roots[@]}"}; do
        [[ "$p" != "$r" ]] || refuse "$arg" "it is the temp dir itself"
        [[ "$p" == "$r"/* && ${#r} -gt ${#root} ]] && root="$r"
    done
    [[ -n "$root" ]] || refuse "$arg" "$2 is under no temp dir"
    rel="${p#"$root"/}"
    [[ "$rel" == */* && "${rel%%/*}" =~ ^tmp\.[A-Za-z0-9]{6,}$ ]] && return 0
    [[ "$rel" == claude* && "/$rel" == */scratchpad/?* ]] && return 0
    refuse "$arg" "$2 is not at least one level inside a scratchpad folder or a folder mktemp made"
}

usage() { echo "usage: scratch.sh new <scratchpad> <name> | scratch.sh rm <path>..." >&2; exit 2; }
verb="${1:-}"; shift
case "$verb" in
    new) (( $# == 2 )) || usage ;;
    rm) (( $# )) || usage ;;
    *) usage ;;
esac

if [[ "$verb" == new ]]; then
    pad="$1" name="$2"
    is_windows && pad="${pad//\\//}"
    # Windows reads a colon as a drive or a stream, and rm refuses a base name that holds one.
    [[ -n "$name" && "$name" != */* && "$name" != *\\* && "$name" != *:* && "$name" != *..* && "$name" != . ]] ||
        refuse "$name" "a folder name is one word, with no slash, colon or .."
    case "/$pad/" in */../*) refuse "$pad" "it has a .. component" ;; esac
    dir="$(physical "$pad")" || refuse "$pad" "it is no folder"
    p="${dir%/}/$name"
    [[ ! -e "$p" && ! -L "$p" ]] || refuse "$p" "it exists; pick a fresh name"
    judge "$p" "$p"
    mkdir -- "$p" || exit 1
    # The file tools read Git Bash's /tmp as C:/tmp, so the path is printed the Windows way there.
    if is_windows && command -v cygpath >/dev/null 2>&1; then cygpath -m "$p"; else printf '%s\n' "$p"; fi
    exit 0
fi

todo=()
for arg in "$@"; do
    p="$arg"
    is_windows && p="${p//\\//}"
    while [[ "$p" == ?*/ ]]; do p="${p%/}"; done
    case "/$p/" in */../*) refuse "$arg" "it has a .. component" ;; esac
    base="${p##*/}"; parent="${p%/*}"
    [[ "$p" == */* ]] || parent=.
    [[ -n "$parent" ]] || parent=/
    [[ -n "$base" && "$base" != . ]] || refuse "$arg" "it names no entry of a folder"
    if is_windows; then
        [[ "$parent" =~ ^[A-Za-z]:$ ]] && parent+=/
        [[ "$base" != *:* ]] || refuse "$arg" "it names a drive, or a path relative to one"
    fi
    dir="$(physical "$parent")" || continue
    p="${dir%/}/$base"
    [[ ! -L "$p" ]] || refuse "$arg" "it is a link"
    [[ -e "$p" ]] || continue
    judge "$arg" "$p"
    todo+=("$p")
done
rc=0
for p in ${todo[@]+"${todo[@]}"}; do command rm -rf -- "$p" || rc=1; done
exit "$rc"
