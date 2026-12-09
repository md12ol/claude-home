#!/usr/bin/env bash
# Shared helpers for the per-skill test files (skills/<skill>/tests.sh). Source it; do not run it.
# A test file gets: $S (hooks dir), $ROOT_DIR (the config repo), $TMP (its own scratch dir, removed
# by the runner, or on exit where the file runs alone), a git config of its own, TZ set so the run
# starts between 12:00 and 13:00 local time, and
# `check`, `has`, `ascii`, `repo`, `proj`, `run_skill`,
# plus the faster `run_skill_env`, `capture` and `check_has`.
#
# One script run read several ways, with env.sh evaluated once for the fixture:
#
#     cd "$P" && capture save state SLUG=a [-- args...]   # run_skill_env once: output in $out, status in $rc
#     check_has "state: lists the plan" 1 '^plan: a$'
#     check "state: exit 0" 0 "$rc"
#
# `repo` and `proj` copy a fixture built once per test file, so each costs one `cp -r` instead of
# `git init`s and commits.
set -uo pipefail
# A clock near local noon for the checks and every script they run: a check that reads today's date
# once and a script that reads it again later then agree, even on a run that crosses midnight. The
# zone name has three letters, the only form Windows git reads.
_h="$(date -u +%H)"; export TZ="TST$((10#$_h - 12))"
S="${S:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks" && pwd)}"
ROOT_DIR="$(dirname "$S")"
# The scripts under test find env.sh through the config dir (skills/env-lib.sh), so it is this tree:
# else they would run the installed hooks, or find none under an empty HOME. A case that sets its
# own CLAUDE_CONFIG_DIR still wins.
export CLAUDE_CONFIG_DIR="$ROOT_DIR"
# shellcheck source=../hooks/lib.sh
. "$S/lib.sh"
# TEST_TMP, not TMP: Windows sets TMP to the shared temp folder, where runs would collide.
TMP="${TEST_TMP:-$(mktemp -d)}" && TMP="$(canon_dir "$TMP")"
[[ -n "${TEST_TMP:-}" ]] || trap 'rm -rf -- "$TMP"' EXIT
# Run alone, a file's par jobs ignore SIGINT and would write on into the removed $TMP, so an
# interrupt stops their process groups first. Under skills/test.sh they share the group it stops.
_par_pids=()
[[ -n "${TEST_TMP:-}" ]] || trap 'for j in "${_par_pids[@]}"; do kill -TERM -- "-$j" 2>/dev/null; done; wait; exit 130' INT TERM HUP
# TT: $TMP as env-lib.sh tool_path prints it for the file tools (C:/... when Git Bash spells it /tmp).
# Read by the tests.sh files that source this.
# shellcheck disable=SC2034
{ TT="$TMP"; [[ "$TMP" =~ ^/[A-Za-z](/|$) ]] || ! command -v cygpath >/dev/null 2>&1 || TT="$(cygpath -m "$TMP")"; }
# Fixture templates, the env cache and capture's output live outside $TMP, which some tests scan.
_fix="${TEST_FIXTURES:-$TMP/.fixtures}" && mkdir -p "$_fix"
# What a script under test makes with mktemp goes when the scratch dir goes: the user's temp folder
# keeps it for good on Windows.
export TMPDIR="$_fix/tmp"; mkdir -p "$TMPDIR"
printf '[user]\n\tname = Test\n\temail = test@example.com\n[init]\n\tdefaultBranch = main\n[commit]\n\tgpgsign = false\n' > "$TMP/gitconfig"
# The ceiling: a fixture that is no repo would else resolve to a repo above the scratch dir, and the
# scripts under test would write to that one.
export GIT_CONFIG_GLOBAL="$TMP/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="${TMP%/*}"
unset CLAUDE_PROJECT_DIR CLAUDE_DIR PROJECT_DIR CHECKOUT_DIR CLAUDE_CODE_SESSION_ID
pass=0 fail=0 _env_n=0
check() {  # check <name> <expected> <actual>
    if [[ "$2" == "$3" ]]; then pass=$((pass + 1)); echo "PASS $1"
    else fail=$((fail + 1)); printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}
# _count <regex> <text>: sets _n to the lines of <text> matching the ERE, as `grep -cE` counts them.
# Bash's =~ reads the same ERE except backslash classes such as \s and \b, which go to grep.
# The text goes through a file: under Git Bash a `< <(...)` can read another process's data, and a
# here-string of 64 KiB or more hangs.
_count() {
    local l re="$1" grep_only='\\[[:alnum:]<>]' f="$_fix/count.$BASHPID"
    printf '%s\n' "$2" >"$f"
    if [[ "$re" =~ $grep_only ]]; then _n="$(grep -cE -- "$re" "$f")"; return; fi
    _n=0
    while IFS= read -r l; do [[ "$l" =~ $re ]] && _n=$((_n + 1)); done <"$f"
}
tp() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }   # tp <path>: as tool_path prints it
has() { _count "$1" "$2"; echo "$_n"; }                          # has <regex> <text>: matching lines
# check_has <name> <expected count> <regex> [text]: check on has's count, with no subshell; text
# defaults to $out from `capture`.
check_has() { _count "$3" "${4-${out-}}"; check "$1" "$2" "$_n"; }
ascii() { sed 's/`[^`]*`//g' <<<"$1" | LC_ALL=C grep -cE ' [^ -~]+ ' | head -1; }   # separators outside code spans
# repo <dir>: one commit on main. A template made under another git config would carry its identity
# and branch, so only the test's own config uses it.
repo() {
    if [[ -e "$1/.git" || "${GIT_CONFIG_GLOBAL:-}" != "$TMP/gitconfig" ]]; then
        git init -q "$1" && git -C "$1" commit -q --allow-empty -m init; return
    fi
    [[ -d "$_fix/repo/.git" ]] || { git init -q "$_fix/repo" && git -C "$_fix/repo" commit -q --allow-empty -m init; } || return
    mkdir -p "$1" && cp -r "$_fix/repo/." "$1/"
}
# proj <dir> [conf lines...]: a project in a shared root, with its own docs repo and work/ tree
_proj_new() {
    local d="$1"; shift
    mkdir -p "$d/.claude/work/current" "$d/.claude/work/parked" && repo "$d" >/dev/null
    printf '%s\n' "$@" > "$d/.claude/project.conf"
    git init -q "$d/.claude" && git -C "$d/.claude" add -A && git -C "$d/.claude" commit -q -m init
}
proj() {
    local d="$1"; shift
    [[ ! -e "$d" && "${GIT_CONFIG_GLOBAL:-}" == "$TMP/gitconfig" ]] || { _proj_new "$d" "$@"; return; }
    [[ -d "$_fix/proj/.claude/.git" ]] || _proj_new "$_fix/proj" || return
    mkdir -p "$d" && cp -r "$_fix/proj/." "$d/" || return
    [[ $# -gt 0 ]] || return 0
    printf '%s\n' "$@" > "$d/.claude/project.conf"
    git -C "$d/.claude" commit -q --amend -a -m init
}
# run_skill <skill> <script> [env...]: runs skills/<skill>/<script>.sh from $PWD with the given
# VAR=value pairs, stdout and stderr together, so a test reads what the session would read.
run_skill() { local sk="$1" sc="$2"; shift 2; env "$@" bash "$ROOT_DIR/skills/$sk/$sc.sh" 2>&1; }
# run_skill_env <skill> <script> [env...] [-- args...]: run_skill, but env.sh is evaluated once per
# $PWD, HOME, CLAUDE_CONFIG_DIR and env pairs, and later runs with the same ones reuse it; the
# script's arguments go after `--`. The cache survives $(...), so call env_forget after changing
# what env.sh reads: project.conf, the branch, the owner.
run_skill_env() {
    local sk="$1" sc="$2" key l ef="" new="" rc pairs=()
    shift 2
    while [[ $# -gt 0 && "$1" != -- ]]; do pairs+=("$1"); shift; done
    [[ $# -eq 0 ]] || shift
    key="$PWD|$HOME|${CLAUDE_CONFIG_DIR:-}|${pairs[*]}" && key="${key@Q}"
    if [[ -f "$_fix/env.idx" ]]; then
        while IFS= read -r l; do [[ "${l#* }" == "$key" ]] && { ef="$_fix/env.${l%% *}"; break; }; done < "$_fix/env.idx"
    fi
    [[ -n "$ef" ]] || new="$_fix/env.$BASHPID-$((++_env_n))"
    # shellcheck disable=SC2016
    env "${pairs[@]}" bash -c '
        if [[ -n "$1" ]]; then . "$1"
        else
            env_soft=1; . "$3"; unset env_soft
            [[ -z "$env_path" ]] || {
                printf "%s=%q\n" env_path "$env_path" lib_path "$lib_path" env_inherited "$env_inherited" \
                    _el_out "$_el_out" _el_loaded "$_el_loaded"
                printf "%s\n" "$_el_out"
            } > "$2"
        fi
        _rse_script="$4"; shift 4; . "$_rse_script" "$@"' _ "$ef" "$new" "$ROOT_DIR/skills/env-lib.sh" "$ROOT_DIR/skills/$sk/$sc.sh" "$@" 2>&1
    rc=$?
    [[ -z "$new" || ! -s "$new" ]] || printf '%s %s\n' "${new##*/env.}" "$key" >> "$_fix/env.idx"
    return "$rc"
}
env_forget() { : > "$_fix/env.idx"; }                            # drops run_skill_env's cache
# capture <skill> <script> [env...] [-- args...]: run_skill_env once, its output in $out
# (trailing newlines dropped, as $(...) drops them) and its exit status in $rc, for several checks
# on one run.
capture() {
    local f="$_fix/out.$BASHPID"
    run_skill_env "$@" > "$f"
    # Read by the tests.sh files that source this.
    # shellcheck disable=SC2034
    rc=$?
    out=""; IFS= read -r -d '' out < "$f"
    while [[ "$out" == *$'\n' ]]; do out="${out%$'\n'}"; done
}
# par <function>: runs a section that shares no fixture with the rest as a background job, from
# zeroed counts; par_collect <function>... waits, then prints and counts each one's output in order.
# Build the first proj or repo before any par, or the jobs race to build the template.
par() {
    [[ -n "${TEST_TMP:-}" ]] || set -m
    ( pass=0 fail=0
      if declare -F "$1" >/dev/null; then "$1"; else fail=1; echo "FAIL section $1 is not defined before its par"; fi
      echo "par $pass $fail" ) > "$_fix/par.$1" 2>&1 &
    _par_pids+=("$!")
    set +m
}
par_collect() {
    local s l done
    wait
    for s in "$@"; do
        done=""
        while IFS= read -r l; do
            if [[ "$l" =~ ^par\ ([0-9]+)\ ([0-9]+)$ ]]; then pass=$((pass + BASH_REMATCH[1])); fail=$((fail + BASH_REMATCH[2])); done=1
            else printf '%s\n' "$l"; fi
        done < "$_fix/par.$s"
        [[ -n "$done" ]] || { fail=$((fail + 1)); echo "FAIL section $s stopped before its last case"; }
    done
}
summary() { echo; echo "passed=$pass failed=$fail"; [[ $fail -eq 0 ]]; }
