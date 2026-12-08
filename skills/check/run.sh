#!/usr/bin/env bash
# Runs a project's check commands and prints one evidence line per command. Used by /check.
#
#     bash run.sh [--dir <checkout>] [--repo <name> | --all] [--base <ref>] [--no-audit]
#
# --dir runs it as if started in <checkout> (/done passes the checkout that holds the task branch).
# Commands, per target repo: TEST_CMD, BUILD_CMD, LINT_CMD, FMT_CMD from project.conf, then every
# `label: command` line of the ```check blocks in $CLAUDE_DIR/local/check.md that applies to it:
# lines before any `[<repo>]` header (or under `[*]`) apply to every repo, the rest to <repo> only.
# Status: PASS (exit 0), SKIP (empty command, or exit 77, the automake skip code, so a command can
# skip itself when its data is missing, or exit 127 on a local/check.md line, an optional tool that
# is not installed), FAIL (anything else, including exit 127 on a project.conf command: a project's
# own test, build, lint or format command must exist); the comment audit, and the test-style audit
# over changed test files (a `test-audit` line only when one changed), report HITS.
# First, unless CHECK_LOCAL is set: $CLAUDE_DIR/local/check.md, whole, between `--- local/check.md
# (wins over this file) ---` and `--- end of local/check.md`, and where $CLAUDE_DIR/skills/check/local.sh
# exists, `== <path> runs the checks`, after which that script runs with these flags and CHECK_LOCAL=1.
# While a command runs, `running: <label> (<n>s)` every CHECK_HEARTBEAT seconds (60), since a suite
# can run for many minutes and silence reads as a hang. A FAIL is followed by its first error lines (when
# they sit above the tail) and its last CHECK_TAIL (15) lines; HITS by each hit as `<file>:<line>
# [<rule>] <comment>`, at most 20.
# Reuse: a repo whose commands all passed less than 24 hours ago on the same clean tree, with the
# same commands, local.sh and resolved tools, prints that run's evidence lines after `== reused from
# <YYYY-MM-DD HH:MM> ...` instead of running them, and the summary says `reused from <stamp>`; the
# comment audit always runs. FRESH=1 runs everything. The result lives in <git dir>/claude-check.last.
# Each repo's header is followed by `== checked commit: <id> (<branch>|detached)`, its HEAD, which
# /done takes as recheck.sh's SINCE; a reused result prints it too.
# Before the summary, one `plan: <item> | <its Verify by:>` line per `[~]` item of
# $CLAUDE_DIR/$WORK_CURRENT/plan.md (`(no Verify by)` when it has none), or `plan: none` when no
# item is `[~]`; nothing when there is no plan.md.
# The summary's `logs in` is this run's log directory, or on a run that wrote no log, the reused
# result's (`none` when there is neither). Exits 1 when a command failed, 2 on a usage error (--repo
# with --all, or a --repo name not in SUB_REPOS where it is set), else 0. Writes nothing outside its
# own log directory and that file.
set -uo pipefail
# Loops read pipes in this shell: under Git Bash a `< <(...)` can read another process's data.
shopt -s lastpipe

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
args=()   # handed to a project's local.sh; --dir is spent on the cd below
want_repo="" all=no base="" audit=yes
while (($#)); do
    [[ "$1" == --dir ]] || args+=("$1")
    case "$1" in
        --dir) [[ $# -ge 2 ]] && cd "$2" 2>/dev/null || { echo "check: no checkout at ${2:-}" >&2; exit 2; }; shift 2; continue ;;
        --repo) want_repo="${2:-}"; args+=("${2:-}"); shift ;;
        --all) all=yes ;;
        --base) base="${2:-}"; args+=("${2:-}"); shift ;;
        --no-audit) audit=no ;;
        *) echo "usage: run.sh [--dir <checkout>] [--repo <name> | --all] [--base <ref>] [--no-audit]" >&2; exit 2 ;;
    esac
    shift
done
[[ -z "$want_repo" || "$all" == no ]] || { echo "usage: --repo and --all together; give one" >&2; exit 2; }

# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
[[ -n "$env_path" ]] || { echo "check: $(env_noenv_line)" >&2; exit 2; }

# The addendum is printed and the project's local.sh takes over before any command runs, so neither
# depends on the session reading local/check.md. local.sh calls a run.sh again; CHECK_LOCAL stops
# that one from handing over a second time.
if [[ -z "${CHECK_LOCAL:-}" && -n "${CLAUDE_DIR:-}" ]]; then
    if [[ -f "$CLAUDE_DIR/local/check.md" ]]; then
        echo "--- local/check.md (wins over this file) ---"; tr -d '\r' <"$CLAUDE_DIR/local/check.md"; echo "--- end of local/check.md"
    fi
    if [[ -f "$CLAUDE_DIR/skills/check/local.sh" ]]; then
        echo "== $(tool_path "$CLAUDE_DIR/skills/check/local.sh") runs the checks"
        CHECK_LOCAL=1 exec bash "$CLAUDE_DIR/skills/check/local.sh" ${args[@]+"${args[@]}"}
    fi
fi

phys() { (cd "$1" 2>/dev/null && pwd -P); }

# The checkout the session stands in, which in a worktree is the worktree itself (env.sh's
# CHECKOUT_DIR is the main checkout). The docs repo is never a target: inside it, use the project.
top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [[ -n "$top" && -n "${CLAUDE_DIR:-}" && "$(phys "$top")" == "$(phys "$CLAUDE_DIR")" ]]; then top=""; fi

names=() dirs=()
if [[ -n "${SUB_REPOS:-}" && -n "${CLAUDE_DIR:-}" ]]; then
    # Sub-repos sit beside the physical .claude (<root>/<repo>), whatever symlink led here.
    root="$(dirname "$(phys "$CLAUDE_DIR")")"
    pick() {
        if [[ "$1" == "${REPO:-}" && -n "$top" ]]; then names+=("$1"); dirs+=("$top")
        else names+=("$1"); dirs+=("$root/$1"); fi
    }
    if [[ -n "$want_repo" && " $SUB_REPOS " != *" $want_repo "* ]]; then
        echo "usage: --repo $want_repo is not in SUB_REPOS ($SUB_REPOS)" >&2; exit 2
    elif [[ -n "$want_repo" ]]; then pick "$want_repo"
    elif [[ "$all" == yes || -z "${REPO:-}" ]]; then for r in $SUB_REPOS; do pick "$r"; done
    else pick "$REPO"; fi
else
    d="${top:-${PROJECT_DIR:-$PWD}}"
    names+=("${want_repo:-$(basename "$d")}"); dirs+=("$d")
fi

# local/check.md -> "section|label|command" lines. The separator is | because `read` collapses
# leading tabs, which would drop an empty section; a | inside the command stays in the last field.
local_cmds=""
if [[ -n "${CLAUDE_DIR:-}" && -f "$CLAUDE_DIR/local/check.md" ]]; then
    local_cmds="$(tr -d '\r' <"$CLAUDE_DIR/local/check.md" | awk '
        /^```check[[:space:]]*$/ { inb = 1; sec = ""; next }
        inb && /^```/ { inb = 0; next }
        !inb { next }
        /^[[:space:]]*(#|$)/ { next }
        /^\[[^]]+\][[:space:]]*$/ { sec = $0; gsub(/^\[|\][[:space:]]*$/, "", sec); next }
        {
            i = index($0, ":"); if (!i) { print "note: local/check.md line with no `label:` ignored: " $0 > "/dev/stderr"; next }
            label = substr($0, 1, i - 1); cmd = substr($0, i + 1)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", label); gsub(/^[[:space:]]+/, "", cmd)
            print sec "|" label "|" cmd
        }')"
fi

logdir="$(tool_path "$(mktemp -d "${TMPDIR:-/tmp}/check.XXXXXX")")"
n=0 pass=0 fail=0 skip=0 hits=0
tmo=(); command -v timeout >/dev/null 2>&1 && tmo=(timeout "${CHECK_TIMEOUT:-1800}")

sep=' - '   # separates the fields of an evidence line
clean() { tr -d '\r' | sed -E 's/\x1b\[[0-9;]*[A-Za-z]//g; s/^[[:space:]]+//; s/[[:space:]]+$//' | cut -c1-160; }

rec=""   # the evidence lines of the repo being checked, stored when they all pass
emit() {  # emit <STATUS> <label> <text>
    local l; l="$(printf '%-5s %-14s %s' "$1" "$2" "$3")"
    echo "$l"; rec+="$l"$'\n'
    case "$1" in PASS) ((pass++)) ;; FAIL) ((fail++)) ;; SKIP) ((skip++)) ;; HITS) ((hits++)) ;; esac
}

# A formatter that rewrites files would change the tree a check is meant to observe.
writes_files() {
    [[ "$1" =~ (^|[[:space:]])(--write|-w)([[:space:]]|$) ]] && return 0
    [[ "$1" =~ (cargo[[:space:]]+fmt|rustfmt|ruff[[:space:]]+format|black|prettier|gofmt|clang-format) ]] || return 1
    [[ "$1" =~ (--check|--diff|--dry-run) ]] && return 1
    # -l lists files in gofmt and prettier only; to black it is the line length.
    [[ "$1" =~ (gofmt|prettier) && "$1" =~ (^|[[:space:]])-l([[:space:]]|$) ]] && return 1
    return 0
}

# A failing log's first error lines (each with the two after it) when they sit above the tail, then
# the tail, so the cause and the summary both show without opening the log.
fail_lines() {  # fail_lines <log>
    tr -d '\r' <"$1" | sed -E 's/\x1b\[[0-9;]*[A-Za-z]//g' | grep -v '^[[:space:]]*$' |
        awk -v t="${CHECK_TAIL:-15}" -v f="${CHECK_FIRST:-15}" '
        { l[NR] = $0 }
        END {
            start = NR - t + 1; if (start < 1) start = 1
            for (i = 1; i < start && k < f; i++) {
                if (l[i] ~ /FAIL|Error|ERROR|error(:|\[)|panicked|[Aa]ssert|Traceback/) after = 3
                if (after > 0) { if (!k) print "      first error lines:"; print "      | " l[i]; k++; after-- }
            }
            if (k) printf "      last %d lines:\n", NR - start + 1
            for (i = start; i <= NR; i++) print "      | " l[i]
        }' | cut -c1-200
}

run_cmd() {  # run_cmd <label> <command> <dir> <empty-reason> [conf|local]
    local label="$1" cmd="$2" dir="$3" src="${5:-local}" log rc t0 secs line status pid hb beat="${CHECK_HEARTBEAT:-60}"
    if [[ -z "$cmd" ]]; then emit SKIP "$label" "$4"; return; fi
    if [[ "$label" == fmt ]] && writes_files "$cmd"; then
        emit SKIP "$label" "\`$cmd\` would rewrite files; set FMT_CMD to its check mode"; return
    fi
    n=$((n + 1)); log="$logdir/$n-${label//[^A-Za-z0-9_.-]/_}.log"
    t0=$SECONDS
    (cd "$dir" && env_restore && "${tmo[@]}" bash -c "$cmd") >"$log" 2>&1 </dev/null &
    pid=$!
    # sleep's own output goes to /dev/null so a killed heartbeat leaves nothing holding the pipe open.
    (while sleep "$beat" >/dev/null 2>&1 && kill -0 "$pid" 2>/dev/null; do
        echo "running: $label ($((SECONDS - t0))s)"; done) &
    hb=$!
    wait "$pid"; rc=$?
    kill "$hb" 2>/dev/null; wait "$hb" 2>/dev/null
    secs=$((SECONDS - t0))
    case "$rc:$src" in 0:*) status=PASS ;; 77:*|127:local) status=SKIP ;; *) status=FAIL ;; esac
    line=""
    [[ "$status" == FAIL ]] && line="$(grep -iE 'error|fail|panic|assert' "$log" | tail -n1 | clean)"
    [[ -n "$line" ]] || line="$(grep -v '^[[:space:]]*$' "$log" | tail -n1 | clean)"
    if [[ "$rc:$src" == 127:conf && "$line" != *"command not found"* ]]; then
        line="command not found${line:+: $line}"
    fi
    [[ "$rc" == 124 && ${#tmo[@]} -gt 0 ]] && line="timed out after ${CHECK_TIMEOUT:-1800}s"
    emit "$status" "$label" "exit $rc${sep}${secs}s${sep}\`$cmd\`${sep}${line:-(no output)}"
    [[ "$status" != FAIL ]] || fail_lines "$log"
}

# The comment-style skill's coverage.sh names the audit and the files it reads, so a language-limited
# project audit (one that reads .rs only) never reports a file it did not read as clean.
cov=""
for c in "$here/../comment-style/coverage.sh" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/comment-style/coverage.sh"; do
    [[ -f "$c" ]] && { cov="$c"; break; }
done
# shellcheck source=../comment-style/coverage.sh
[[ -n "$cov" ]] && . "$cov"

run_audit() {  # run_audit <dir>
    local dir="$1" fallback="" name mb="" f out files=() hit=() first="" audited=0 uncovered=() nc="" lines="" k
    [[ -n "$cov" ]] || { emit SKIP comment-audit "no comment-style/coverage.sh beside this skill"; return; }
    for c in "$(dirname "$cov")/audit.sh" "$here/../comment-style/audit.sh"; do
        [[ -f "$c" ]] && { fallback="$c"; break; }
    done
    audit_pick "${CLAUDE_DIR:-}" "$fallback"
    [[ -n "$AUDIT" && -f "$AUDIT" ]] || { emit SKIP comment-audit "no audit script found"; return; }
    name="${AUDIT##*/}"
    git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || { emit SKIP comment-audit "not a git checkout"; return; }
    audit_changed "$dir" ${base:+"$base"}
    [[ -z "$AUDIT_BASE_NOTE" ]] || echo "$AUDIT_BASE_NOTE"
    mb="$AUDIT_BASE" files=(${AUDIT_FILES[@]+"${AUDIT_FILES[@]}"})
    ((${#files[@]})) || { emit SKIP comment-audit "no changed code files since ${mb:0:10}"; return; }
    for f in "${files[@]}"; do
        audit_covers "$f" || { uncovered+=("$f"); continue; }
        audited=$((audited + 1))
        out="$(audit_one "$dir" "$f" "${CHECK_TIMEOUT:-1800}")"
        [[ $? != 124 ]] || out+=$'\n'"  [timed out] the audit of $f ran past ${CHECK_TIMEOUT:-1800}s"
        if grep -q '^  \[' <<<"$out"; then
            hit+=("$f"); [[ -n "$first" ]] || first="$(grep -m1 '^  \[' <<<"$out" | clean)"
            printf '%s\n%s\n' "== $f" "$out" >>"$logdir/comment-audit.log"
            # `  [rule]` then `    <n>:<comment>` lines become one `<file>:<n> [rule] <comment>` each.
            lines+="$(awk -v f="$f" '
                /^  \[/ { if (r != "" && !n) print f " " r; r = substr($0, 3); n = 0; next }
                r != "" && match($0, /^    [0-9]+:/) { print f ":" substr($0, 5, RLENGTH - 5) " " r " " substr($0, RLENGTH + 1); n++; next }
                /^  [^ ]/ { if (r != "" && !n) print f " " r; r = "" }
                END { if (r != "" && !n) print f " " r }' <<<"$out" | clean)"$'\n'
        fi
    done
    ((${#uncovered[@]})) && nc="${sep}${#uncovered[@]} not covered ($name reads .${AUDIT_EXTS// / .} only)"
    if ((audited == 0)); then
        emit SKIP comment-audit "none of ${#files[@]} changed files is covered ($name reads .${AUDIT_EXTS// / .} only)"
    elif ((${#hit[@]})); then
        emit HITS comment-audit "${#hit[@]} of $audited audited files: ${hit[*]:0:5}${sep}first: $first$nc"
        k="$(grep -c . <<<"$lines")"
        grep . <<<"$lines" | head -n 20 | sed 's/^/      | /'
        ((k <= 20)) || echo "      | ($((k - 20)) more: $logdir/comment-audit.log)"
    else
        emit PASS comment-audit "$audited changed files clean ($name)$nc"
    fi
    # Each file the audit did not read, by name: "clean" above counts only the files it read.
    for f in ${uncovered[@]+"${uncovered[@]}"}; do printf '      | %s\n' "$(audit_not_covered "$f")"; done
}

# The test-style audit over the changed test files, advisory like the comment audit: HITS, never FAIL.
# Prints nothing when no test file changed.
run_test_audit() {  # run_test_audit <dir>
    local dir="$1" ta="$here/../test-style/audit.sh" f files=() out n
    [[ -n "$cov" && -f "$ta" ]] && git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || return 0
    audit_changed "$dir" ${base:+"$base"}
    for f in ${AUDIT_FILES[@]+"${AUDIT_FILES[@]}"}; do [[ "${f##*/}" =~ ^(tests?|.*_tests?)\.sh$ ]] && files+=("$f"); done
    ((${#files[@]})) || return 0
    out="$(cd "$dir" && bash "$ta" "${files[@]}" 2>&1)"
    n="$(grep -c '^audit: ' <<<"$out")"
    if ((n)); then
        emit HITS test-audit "$n in ${#files[@]} changed test files (test-style)${sep}first: $(grep -m1 '^audit: ' <<<"$out" | sed 's/^audit: //' | clean)"
        grep '^audit: ' <<<"$out" | head -n 20 | sed 's/^audit: /      | /'
    else
        emit PASS test-audit "${#files[@]} changed test files clean (test-style)"
    fi
}

local_for() {  # local_for <repo>: the `label|command` lines of local/check.md that apply to it
    [[ -n "$local_cmds" ]] || return 0
    local sec label cmd
    while IFS='|' read -r sec label cmd; do
        [[ -z "$sec" || "$sec" == "*" || "$sec" == "$1" ]] && printf '%s|%s\n' "$label" "$cmd"
    done <<<"$local_cmds"
}

# The key of a repo's check: its tree, every command with the path its tools resolve to (so a moved
# toolchain reruns), local.sh and this script. Empty when the tree is dirty or not a git checkout.
reuse_key() {  # reuse_key <dir> <repo>
    local dir="$1" tree c w cmds
    tree="$(git -C "$dir" rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null)" || return 0
    [[ -z "$(git -C "$dir" status --porcelain --untracked-files=all 2>&1)" ]] || return 0
    cmds="$(printf '%s\n' "test|${TEST_CMD:-}" "build|${BUILD_CMD:-}" "lint|${LINT_CMD:-}" "fmt|${FMT_CMD:-}"; local_for "$2")"
    {
        echo "tree $tree"; printf '%s\n' "$cmds"
        while IFS= read -r c; do
            # The first word of each `&&`, `||`, `;` or `|` segment, past any VAR=value prefix.
            awk '{
                n = split($0, seg, /&&|\|\||;|\|/)
                for (j = 1; j <= n; j++) {
                    m = split(seg[j], f, /[ \t]+/)
                    for (i = 1; i <= m; i++) if (f[i] != "" && f[i] !~ /=/) { print f[i]; break }
                }
            }' <<<"${c#*|}" | while IFS= read -r w; do
                echo "tool $w $(cd "$dir" && env_restore && command -v -- "$w" 2>/dev/null)"
            done
        done <<<"$cmds"
        [[ -n "${CLAUDE_DIR:-}" && -f "$CLAUDE_DIR/skills/check/local.sh" ]] && cat "$CLAUDE_DIR/skills/check/local.sh"
        cat "${BASH_SOURCE[0]}"
    } | git hash-object --stdin
}

# The stored result: `key <key>`, `time <epoch> <YYYY-MM-DD HH:MM>`, `logs <dir>`, then its lines.
reuse_file() { local g; g="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)" && echo "$g/claude-check.last"; }

reused=""   # the oldest stamp among the repos whose result was reused
for i in "${!names[@]}"; do
    name="${names[$i]}" dir="${dirs[$i]}"
    echo "== $name  ($(tool_path "$dir"))"
    if [[ ! -d "$dir" ]]; then emit SKIP "$name" "no checkout at $dir"; continue; fi
    ck="$(git -C "$dir" rev-parse --short HEAD 2>/dev/null)" &&
        echo "== checked commit: $ck ($(git -C "$dir" branch --show-current 2>/dev/null | grep . || echo detached))"
    key="$(reuse_key "$dir" "$name")" store=""
    [[ -n "$key" ]] && store="$(reuse_file "$dir")"
    reuse_hit=no
    if [[ -n "$store" && -z "${FRESH:-}" && -f "$store" ]] && [[ "$(sed -n '1s/^key //p' "$store")" == "$key" ]]; then
        read -r when stamp <<<"$(sed -n '2s/^time //p' "$store")"
        if [[ "$when" =~ ^[0-9]+$ ]] && (($(date +%s) - when >= 0 && $(date +%s) - when < 86400)); then reuse_hit=yes; fi
    fi
    if [[ "$reuse_hit" == yes ]]; then
        reused_logs="$(sed -n '3s/^logs //p' "$store")"
        echo "== reused from $stamp: same clean tree, commands and tools; FRESH=1 reruns${sep}logs in $reused_logs"
        sed '1,3d' "$store" | while IFS= read -r l; do
            echo "$l"
            case "${l%% *}" in PASS) ((pass++)) ;; SKIP) ((skip++)) ;; esac
        done
        [[ -n "$reused" && "$reused" < "$stamp" ]] || reused="$stamp"
    else
        rec="" fail0=$fail
        if [[ -z "${TEST_CMD:-}${BUILD_CMD:-}${LINT_CMD:-}${FMT_CMD:-}" ]]; then
            emit SKIP conf "TEST_CMD, BUILD_CMD, LINT_CMD, FMT_CMD all empty"
        else
            run_cmd test  "${TEST_CMD:-}"  "$dir" "TEST_CMD empty"  conf
            run_cmd build "${BUILD_CMD:-}" "$dir" "BUILD_CMD empty" conf
            run_cmd lint  "${LINT_CMD:-}"  "$dir" "LINT_CMD empty"  conf
            run_cmd fmt   "${FMT_CMD:-}"   "$dir" "FMT_CMD empty"   conf
        fi
        local_for "$name" | while IFS='|' read -r label cmd; do
            [[ -n "$label" ]] && run_cmd "$label" "$cmd" "$dir" "empty in local/check.md" local
        done
        if [[ -n "$store" ]]; then
            if ((fail == fail0)); then
                printf 'key %s\ntime %s %s\nlogs %s\n%s' "$key" "$(date +%s)" "$(date '+%Y-%m-%d %H:%M')" "$logdir" "$rec" >"$store.tmp" &&
                    mv -f "$store.tmp" "$store"
            else
                rm -f "$store"   # a failure on this tree outranks an older pass on it
            fi
        fi
    fi
    [[ "$audit" == yes ]] && { run_audit "$dir"; run_test_audit "$dir"; }
done

# The [~] items printed, so the report matches them against the lines above instead of finding them.
plan="${CLAUDE_DIR:-}/${WORK_CURRENT:-}/plan.md"
if [[ -n "${CLAUDE_DIR:-}" && -n "${WORK_CURRENT:-}" && -f "$plan" ]]; then
    tr -d '\r' <"$plan" | awk '
        function flush() { if (item != "") print "plan: " item " | " (vb != "" ? vb : "(no Verify by)"); item = ""; vb = "" }
        /^[[:space:]]*([-*]|[0-9]+\.) \[.\] / {
            flush()
            if ($0 ~ /^[[:space:]]*([-*]|[0-9]+\.) \[~\] /) {
                item = $0; sub(/^[[:space:]]*([-*]|[0-9]+\.) \[~\] +/, "", item)
                sub(/ *\(unverified since [0-9-]+\)/, "", item); any = 1
            }
            next
        }
        item != "" && /^[[:space:]]+Verify by:/ { vb = $0; sub(/^[[:space:]]+Verify by:[[:space:]]*/, "", vb); next }
        item != "" && !/^[[:space:]]+[^[:space:]]/ { flush() }
        END { flush(); if (!any) print "plan: none" }'
fi

# A fully reused run wrote no log of its own: name the stored ones instead of an empty directory.
rmdir "$logdir" 2>/dev/null && logdir="${reused_logs:-none}"
echo "== summary: $pass pass, $fail fail, $skip skip, $hits hits${reused:+${sep}reused from $reused}${sep}logs in $logdir"
((fail == 0))
