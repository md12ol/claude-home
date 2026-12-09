#!/usr/bin/env bash
# Tests every hook in this folder against throwaway repos in each project shape (a single project,
# a sub-repo project with SUB_REPOS, a shared one with owners.txt and MACHINES=multi) plus a linked worktree. Self-contained:
# fixtures live in a temp dir with their own git config; nothing outside it is written. The groups
# below run in parallel, each in a temp dir and config repo of its own; their output prints in order.
#
#     bash ~/.claude/hooks/test.sh                  # PASS/FAIL per case, a summary, exit 1 on any FAIL
#     ONLY="lib pull" bash ~/.claude/hooks/test.sh  # those groups alone

set -uo pipefail

S="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$S")"
# shellcheck source=lib.sh
. "$S/lib.sh"
TMP="$(mktemp -d)" && TMP="$(canon_dir "$TMP")"
[[ -n "$TMP" && -d "$TMP" ]] || { echo "no temp dir" >&2; exit 1; }
trap 'rm -rf -- "$TMP"' EXIT
TOP="$TMP" gpids=()
# A background job ignores SIGINT, so an interrupt would leave every group writing into the tree the
# EXIT trap removes. Each runs in a process group of its own (set -m), which a kill of the group
# stops with all it started.
trap 'for j in "${gpids[@]}"; do kill -TERM -- "-$j" 2>/dev/null; done; wait; exit 130' INT TERM HUP
PY="$(find_python)" || { echo "no python" >&2; exit 1; }
# The Windows spelling of $TOP, so win() converts paths under it without starting cygpath.
WTOP=""; command -v cygpath >/dev/null 2>&1 && WTOP="$(cygpath -w "$TOP")"

# Fixture repos get a git config of their own, so the user's hooksPath, signing or default branch
# never leak in. The hooks under test inherit it too. The ceiling: a fixture that is no repo would
# else resolve to a repo above the temp dir, and the hooks under test would fetch or write to it.
printf '[user]\n\tname = Test\n\temail = test@example.com\n[init]\n\tdefaultBranch = main\n[commit]\n\tgpgsign = false\n[advice]\n\tdetachedHead = false\n' > "$TMP/gitconfig"
export GIT_CONFIG_GLOBAL="$TMP/gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="${TOP%/*}"
unset CLAUDE_PROJECT_DIR CLAUDE_DIR PROJECT_DIR CHECKOUT_DIR

# The config repo as a fixture: every hook resolves it through CLAUDE_CONFIG_DIR, so
# the real one is never fetched or touched. Three traps: one per OS list, so the filter has a case.
# It has no origin, so session_start's config pull returns at once; group_pull gives it one.
make_cfg() {
    CFG="$TMP/cfg"; mkdir -p "$CFG"
    touch "$CFG/install.sh" "$CFG/project.conf.example"
    printf '# Traps\n\n### <the mistake it prevents>\n- Applies: all\n- Bites when:\n- Added: <d>\n\n### Everywhere\n- Applies: all\n- Bites when: x\n\n### Only Windows\n- Applies: windows\n- Bites when: y\n\n### Linux or macos\n- Applies: linux macos\n- Bites when: z\n' > "$CFG/traps.md"
    export CLAUDE_CONFIG_DIR="$CFG"
}

pass=0 fail=0
check() {  # check <name> <expected> <actual>
    if [[ "$2" == "$3" ]]; then
        pass=$((pass + 1)); echo "PASS $1"
    else
        fail=$((fail + 1)); printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"
    fi
}
# _count <regex> <text>: sets _n to the lines of <text> matching the ERE, as `grep -cE` counts them.
# Bash's =~ reads the same ERE except backslash classes such as \s and \b, which go to grep.
_count() {
    local l re="$1" grep_only='\\[[:alnum:]<>]'
    if [[ "$re" =~ $grep_only ]]; then _n="$(grep -cE -- "$re" <<<"$2" | head -1)"; return; fi
    _n=0
    while IFS= read -r l; do [[ "$l" =~ $re ]] && _n=$((_n + 1)); done <<<"$2"
}
has() { _count "$1" "$2"; echo "$_n"; }            # has <regex> <text>: number of matching lines
win() {  # win <path>: the Windows form under Git Bash, else the path
    if [[ -n "$WTOP" && "$1" == "$TOP"/* ]]; then local r="${1#"$TOP"}"; echo "$WTOP${r//\//\\}"
    elif command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else echo "$1"; fi
}
# tp <path>: as env.sh and tool_path print it, C:/... for a path under a /tmp $TOP.
MTOP="$TOP"; [[ -n "$WTOP" && ! "$TOP" =~ ^/[A-Za-z](/|$) ]] && MTOP="$(cygpath -m "$TOP")"
tp() { if [[ "$1" == "$TOP"/* ]]; then echo "$MTOP${1#"$TOP"}"; else echo "$1"; fi; }
repo() { git init -q "$1" && git -C "$1" commit -q --allow-empty -m init; }   # repo <dir>: one commit on main
jstr() {  # jstr <text>: sets _j to <text> as a quoted JSON string
    local s="$1"
    s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\t'/\\t}"; s="${s//$'\r'/\\r}"; s="${s//$'\n'/\\n}"
    _j="\"$s\""
}

# ================================================================================================
# lib.sh: resolution (step 0's cases, plus REPO / TRACKER_REPO / owners)
# ================================================================================================
fixture_multi() {  # the sub-repo shape under $L/root: root/.claude its own repo, RepoA and RepoB with .claude -> ../.claude
    L="$TMP/lib"
    mkdir -p "$L/root/.claude/work/RepoA/current" "$L/root/RepoA" "$L/root/RepoB"
    repo "$L/root/.claude"
    repo "$L/root/RepoA"; repo "$L/root/RepoB"
    git -C "$L/root/RepoA" remote add origin https://github.com/acme/RepoA.git
    git -C "$L/root/RepoB" remote add origin git@github.com:acme/RepoB.git
    (cd "$L/root/RepoA" && link ../.claude .claude); (cd "$L/root/RepoB" && link ../.claude .claude)
    printf 'SUB_REPOS="RepoA RepoB"\nWORK_PER_REPO=yes\nTRACKER_CLI=gh\n' > "$L/root/.claude/project.conf"
}

fixture_shared() {  # the shared shape under $G: owners.txt, PEOPLE=shared, MACHINES=multi; `origins` adds bare origins
    G="$TMP/sh"
    if [[ "${1:-}" == origins ]]; then
        git init -q --bare "$G/code.git"; git init -q --bare "$G/docs.git"
        git clone -q "$G/code.git" "$G/shared" 2>/dev/null; git -C "$G/shared" commit -q --allow-empty -m init
        git clone -q "$G/docs.git" "$G/shared/.claude" 2>/dev/null
    else
        repo "$G/shared"; git init -q "$G/shared/.claude"
    fi
    mkdir -p "$G/shared/.claude/work/alice/current" "$G/shared/.claude/work/alice/parked/later" "$G/shared/.claude/work/bob/current"
    cat > "$G/shared/.claude/work/owners.txt" <<'EOF'
# <email> <dir> <display name>; the first line for a dir is canonical
owner@example.com	alice	Alice Brönd
owner.alias@example.com alice
owner.second@example.com   alice   # second alias
bob.brown@example.com bob Bob Brown
EOF
    printf 'PEOPLE=shared\nMACHINES=multi\nISSUES=optional\nTRACKER_CLI=gh\nTRACKER_REPO=acme/shared\nTRACKER_FIRST=yes\nMERGE=pr\nPUSH_WARN=notice\nDOCS_REPO_URL=https://github.com/acme/shared-claude.git\n' > "$G/shared/.claude/project.conf"
    printf '# Plan: Fixture task\n- [ ] a\n- [x] b\n' > "$G/shared/.claude/work/alice/current/plan.md"
    printf '# Plan: Bob task\n' > "$G/shared/.claude/work/bob/current/plan.md"
    printf '**Blocked on:** review.\n' > "$G/shared/.claude/work/alice/parked/later/handoff.md"
    git -C "$G/shared/.claude" add -A && git -C "$G/shared/.claude" commit -q -m docs
    if [[ "${1:-}" == origins ]]; then
        git -C "$G/shared" push -q origin main 2>/dev/null; git -C "$G/shared/.claude" push -q origin main 2>/dev/null
    fi
    git -C "$G/shared" config user.email owner.alias@example.com
}

group_lib() {
    fixture_multi
    git -C "$L/root/RepoA" worktree add -q "$L/root/_wt/RepoA-topic" -b topic 2>/dev/null
    mkdir -p "$L/proj/.claude/work" "$L/proj/src"
    repo "$L/proj"; git -C "$L/proj" worktree add -q "$L/wt/proj/feat" -b feat 2>/dev/null
    repo "$L/proj/.claude"
    echo 'PEOPLE=solo' > "$L/proj/.claude/project.conf"

    # guards: the walk-up from a subdir or from inside .claude finds the wrong docs (contract: skills/resolve.sh prints docs= and project=)
    check "resolve: proj/src, then inside proj/.claude" "$L/proj/.claude|$L/proj|$L/proj|$L/proj/.claude" \
        "$(claude_resolve "$L/proj/src"; echo "$CLAUDE_DIR|$PROJECT_DIR|$CHECKOUT_DIR")|$(claude_resolve "$L/proj/.claude"; echo "$CLAUDE_DIR")"
    # guards: a session in a linked worktree loses the main checkout's docs (contract: skills/resolve.sh prints docs=)
    check "resolve: linked worktree -> main checkout's .claude and checkout" "$L/proj/.claude|$L/proj" \
        "$(claude_resolve "$L/wt/proj/feat"; echo "$CLAUDE_DIR|$CHECKOUT_DIR")"
    # guards: a C:\ cwd from Claude Code not converted by to_posix (platform: Windows paths)
    check "resolve: Windows-form dir" "$L/proj/.claude" "$(claude_resolve "$(win "$L/proj/src")"; echo "$CLAUDE_DIR")"
    # guards: the .claude link resolved to its physical target, in the sub-repo and its _wt worktree (platform: links)
    check "resolve: multi sub-repo -> logical RepoA/.claude and PROJECT_DIR; its _wt worktree -> RepoA/.claude" "$L/root/RepoA/.claude|$L/root/RepoA|$L/root/RepoA/.claude" \
        "$(claude_resolve "$L/root/RepoA"; echo "$CLAUDE_DIR|$PROJECT_DIR")|$(claude_resolve "$L/root/_wt/RepoA-topic"; echo "$CLAUDE_DIR")"
    mkdir -p "$L/fh/.claude" "$L/fh/x"
    # guards: a session outside any project writing work docs into the config repo at ~/.claude (safety)
    check "\$HOME/.claude is never a project" "" "$(HOME="$L/fh"; claude_resolve "$L/fh/x"; echo "$CLAUDE_DIR")"
    # guards: lib.sh in ~/.claude/hooks resolving the config repo as the project (contract: every skill's step 0)
    check "claude_paths resolves from \$PWD, not lib.sh's path" "$L/proj/.claude" "$(cd "$L/proj/src" && claude_paths && echo "$CLAUDE_DIR")"

    lc() { unset CLAUDE_DIR; claude_resolve "$1"; load_conf; resolve_owner; }
    # guards: conf, sub-repo or tracker resolution (contract: skills/resolve.sh prints current=, tracker= and merge=)
    # guards: an ssh origin parsed wrong, so `gh -R` names no repo (contract: TRACKER_REPO feeds every gh -R)
    check "load_conf in a multi sub-repo: SUB_REPOS|MERGE|REPO|WORK_CURRENT|TRACKER_REPO (https); a _wt worktree: REPO|WORK_PARKED; RepoB's ssh TRACKER_REPO" \
        "RepoA RepoB|local|RepoA|work/RepoA/current|acme/RepoA|RepoA|work/RepoA/parked|acme/RepoB" \
        "$(lc "$L/root/RepoA"; echo "$SUB_REPOS|$MERGE|$REPO|$WORK_CURRENT|$TRACKER_REPO")|$(lc "$L/root/_wt/RepoA-topic"; echo "$REPO|$WORK_PARKED")|$(lc "$L/root/RepoB"; echo "$TRACKER_REPO")"
    # guards: the sub-repo project's root, or its .claude, resolving no docs or claiming a repo, so resolve.sh cannot print its STOP (contract: skills/resolve.sh prints STOP: cd into one of)
    check "load_conf at the root (CLAUDE_DIR, then REPO|WORK_CURRENT|TRACKER_REPO empty) and inside .claude (CLAUDE_DIR, then REPO empty)" "$L/root/.claude||||$L/root/.claude|" \
        "$(lc "$L/root"; echo "$CLAUDE_DIR|$REPO|$WORK_CURRENT|$TRACKER_REPO")|$(lc "$L/root/.claude"; echo "$CLAUDE_DIR|$REPO")"
    cp "$L/root/.claude/project.conf" "$TMP/multi.conf"
    printf 'SUB_REPOS="RepoA RepoB"\nWORK_PER_REPO=yes\nTRACKER_REPO=acme/fixed\n' > "$L/root/.claude/project.conf"
    # guards: the configured TRACKER_REPO losing to the origin's (contract: gh -R)
    check "configured TRACKER_REPO wins" "acme/fixed" "$(lc "$L/root/RepoA"; echo "$TRACKER_REPO")"
    repo "$L/bare"; mkdir -p "$L/bare/src/deep"
    # guards: the worktree root the worktree scripts create under (contract: env.sh exports WORKTREES_ROOT, which skills/cleanup-worktrees/survey.sh and skills/sub/worktree.sh read where those skills exist); a repo with no .claude and the session in a subfolder given a root inside its own checkout (safety: the worktrees would show in that repo's git status)
    check "Projects: WORK_CURRENT|REPO|WORKTREES_ROOT default; a repo with no .claude, from a subfolder: beside the checkout" "work/current||$L/proj-worktrees|$L/bare-worktrees" \
        "$(lc "$L/proj/src"; echo "$WORK_CURRENT|$REPO|$WORKTREES_ROOT")|$(cd "$L/bare/src/deep" && unset CLAUDE_DIR && load_conf && echo "$WORKTREES_ROOT")"
    printf '~/wt-root/ \r\n' > "$CFG/worktrees-root"
    # guards: the machine's worktree root not read from the file /setup writes, or winning over a project's own WORKTREES, so the worktree scripts look in a folder the user did not choose (contract: skills/setup/apply.sh writes <config dir>/worktrees-root); a line that is no absolute or ~/ path taken as a root, or a home folder with an & in its name mangled (platform: bash 5.2 reads & in a substitution's replacement as the match)
    check "WORKTREES_ROOT: the machine's root holds one folder per project; a project's WORKTREES wins over it; a relative line is not a root; an & in the home folder stays" "$HOME/wt-root/proj|$L/own|$L/proj-worktrees|/h/a & b/wt/proj" \
        "$(lc "$L/proj/src"; echo "$WORKTREES_ROOT")|$(echo "WORKTREES=$L/own" > "$L/proj/.claude/project.conf"; lc "$L/proj/src"; echo "$WORKTREES_ROOT")|$(echo 'PEOPLE=solo' > "$L/proj/.claude/project.conf"; echo 'rel/wt' > "$CFG/worktrees-root"; lc "$L/proj/src"; echo "$WORKTREES_ROOT")|$(echo '~/wt' > "$CFG/worktrees-root"; HOME='/h/a & b'; lc "$L/proj/src"; echo "$WORKTREES_ROOT")"
    rm -f "$CFG/worktrees-root"; echo 'PEOPLE=solo' > "$L/proj/.claude/project.conf"
    wt_root() { (cd "$1" && unset CLAUDE_DIR && eval "$(bash "$S/env.sh")" && echo "$WORKTREES_ROOT"); }
    { cat "$TMP/multi.conf"; echo 'WORKTREES=_wt'; } > "$L/root/.claude/project.conf"
    # guards: a relative WORKTREES in a sub-repo project resolved against the worktree's cwd, not the project root, so the worktree scripts look in different places (contract: env.sh exports WORKTREES_ROOT, which skills/cleanup-worktrees/survey.sh and skills/sub/worktree.sh read where those skills exist)
    check "WORKTREES_ROOT multi _wt from a _wt worktree" "$(tp "$L/root/_wt")" "$(wt_root "$L/root/_wt/RepoA-topic")"
    cp "$TMP/multi.conf" "$L/root/.claude/project.conf"
    printf 'WORKTREES=../proj-worktrees\n' > "$L/proj/.claude/project.conf"
    # guards: a ../ WORKTREES resolved against the cwd or left unnormalised, so the worktree scripts look in different places (contract: env.sh exports WORKTREES_ROOT, which skills/cleanup-worktrees/survey.sh and skills/sub/worktree.sh read where those skills exist)
    check "WORKTREES_ROOT relative to the project dir" "$(tp "$L/proj-worktrees")" "$(wt_root "$L/proj/src")"
    if is_windows; then
        printf 'WORKTREES="D:\\\\work\\\\wt"\n' > "$L/proj/.claude/project.conf"
        # guards: a D:\ path in a conf left unconverted (platform: Windows paths)
        check "WORKTREES_ROOT Windows-form absolute" "/d/work/wt" "$(wt_root "$L/proj")"
    fi
    echo 'PEOPLE=solo' > "$L/proj/.claude/project.conf"
    mkdir -p "$L/unmanaged/.claude"
    # guards: the main guard's default lost, or a .claude without project.conf counted as managed (safety: block_commands.sh main rule)
    # guards: outside-project detection, which env.sh reports as MANAGED=no, or the CLAUDE_PROJECT_DIR fallback lost (contract: skills/env-lib.sh evaluates env.sh)
    check "MANAGED|is_managed in a project, is_managed without project.conf, CLAUDE_DIR|MANAGED|BLOCK_MAIN outside, CLAUDE_PROJECT_DIR fallback" "yes|yes|no||no|yes|$L/proj/.claude" \
        "$(lc "$L/proj"; echo "$MANAGED|$(is_managed && echo yes || echo no)")|$(claude_resolve "$L/unmanaged"; is_managed && echo yes || echo no)|$(lc "$TMP"; echo "$CLAUDE_DIR|$MANAGED|$BLOCK_MAIN")|$(unset CLAUDE_DIR; CLAUDE_PROJECT_DIR="$L/proj" claude_resolve "$TMP"; echo "$CLAUDE_DIR")"

    fixture_shared
    owner() { (cd "$G/shared" && git config user.email "$1" && unset CLAUDE_DIR && claude_resolve "$PWD" && load_conf && resolve_owner && printf '%s|%s|%s|%s\n' "$OWNER_DIR" "$OWNER_NAME" "$OWNER_EMAIL" "$WORK_CURRENT"); }
    canon="alice|Alice Brönd|owner@example.com|work/alice/current"
    # guards: the owners.txt parse: canonical line, alias, alias with a comment, a second person, unknown (contract: skills/resolve.sh prints STOP: ... is not in work/owners.txt)
    check "owner: canonical / alias / alias with comment / second person / unknown" \
        "$canon / $canon / $canon / bob|Bob Brown|bob.brown@example.com|work/bob/current / |||" \
        "$(owner owner@example.com) / $(owner owner.alias@example.com) / $(owner owner.second@example.com) / $(owner bob.brown@example.com) / $(owner nobody@example.com)"
    cp "$G/shared/.claude/work/owners.txt" "$TMP/owners.lf"; sed -i 's/$/\r/' "$G/shared/.claude/work/owners.txt"
    # guards: a CR left on an owners.txt field (platform: CRLF)
    check "owners.txt with CRLF: owner, then other_owners" "$canon / bob	Bob Brown" \
        "$(owner owner.alias@example.com) / $(cd "$G/shared" && unset CLAUDE_DIR && claude_resolve "$PWD" && load_conf && resolve_owner && other_owners)"
    cp "$TMP/owners.lf" "$G/shared/.claude/work/owners.txt"
    ro() { (cd "$1" && (unset CLAUDE_DIR; claude_paths; load_conf; resolve_owner; require_owner) 2>/dev/null; echo $?); }
    # guards: require_owner passing an unknown owner or a per-repo root (contract: a project's own bin/ scripts, outside this repo, call require_owner and read its exit, as the header of hooks/lib.sh says)
    check "require_owner: dies on an unknown email and at a per-repo root, passes in a sub-repo" "1|1|0" \
        "$(git -C "$G/shared" config user.email nobody@example.com; ro "$G/shared")|$(ro "$L/root")|$(ro "$L/root/RepoA")"
    git -C "$G/shared" config user.email owner.alias@example.com
    # guards: the **Machine:** stamp's shape, which /load parses (contract: skills/load/machine.sh reads the **Machine:** line)
    check "machine_stamp with MACHINES=multi; silent when single" "1|" \
        "$(has '^\*\*Machine:\*\* .+ - saved [0-9-]+ [0-9:]+ - [0-9a-f]+$' "$(cd "$G/shared" && unset CLAUDE_DIR && claude_paths && load_conf && machine_stamp)")|$(cd "$L/proj" && unset CLAUDE_DIR && claude_paths && load_conf && machine_stamp)"

    # --- env.sh
    # guards: env.sh ignoring its dir argument in Windows form (platform: Windows paths); a dir outside every project answered with the project the caller stands in (bit; one more env.sh run, the only one that stands in a project and names a dir outside it)
    check "env.sh dir argument; from inside a project, a dir outside every project names none" "$(tp "$L/proj/.claude")|" \
        "$(cd "$TMP" && eval "$(bash "$S/env.sh" "$(win "$L/proj/src")")" && echo "$CLAUDE_DIR")|$(cd "$L/proj" && eval "$(bash "$S/env.sh" "$(win "$TMP")")" && echo "$CLAUDE_DIR")"
    # guards: env.sh failing outside a project, which kills every skill run there (contract: skills/env-lib.sh)
    check "env.sh exits 0 outside a project" "0|no|" "$(cd "$TMP" && out="$(bash "$S/env.sh")"; rc=$?; eval "$out"; echo "$rc|$MANAGED|$CLAUDE_DIR")"
    cat >> "$G/shared/.claude/project.conf" <<'EOF'
TEST_CMD='echo "a b" && echo $HOME'
BUILD_CMD="echo it's $UNSET_IN_CONF"
LINT_CMD="  'a b' it's  ''' "
FMT_CMD="$(touch conf-ran)"   # a trailing comment
touch conf-ran
EOF
    sed -i 's/$/\r/' "$G/shared/.claude/project.conf"
    # guards: env.sh keeping a CR, or quoting a value so that a skill's eval runs conf text (platform: CRLF; contract: skills/env-lib.sh evaluates env.sh's output)
    # guards: load_conf running the conf, so a cloned repo's project.conf executes outside any prompt (safety; bit)
    check "env.sh on a CRLF project.conf: PUSH_WARN, OWNER_NAME and quoted values round-trip as text; no line runs" \
        "notice|Alice Brönd|echo \"a b\" && echo \$HOME|echo it's \$UNSET_IN_CONF|  'a b' it's  ''' |\$(touch conf-ran)|" \
        "$(cd "$G/shared" && unset CLAUDE_DIR && eval "$(bash "$S/env.sh")" && printf '%s|%s|%s|%s|%s|%s|' "$PUSH_WARN" "$OWNER_NAME" "$TEST_CMD" "$BUILD_CMD" "$LINT_CMD" "$FMT_CMD"; [[ -e conf-ran ]] && echo ran)"
    # guards: /trap global writing a config copy's traps.md, or the real one from a copy (bit);
    # or a private traps file named where the hooks dir is not a config repo, which reads one file (contract: skills/trap/append.sh writes GLOBAL_TRAPS_PRIVATE)
    check "env.sh OS, GLOBAL_TRAPS and GLOBAL_TRAPS_PRIVATE; both empty where the hooks dir is not a config repo" "$(os_name)|$(tp "$CFG/traps.md")|$(tp "$CFG/traps.local.md")||" \
        "$(cd "$L/proj" && unset CLAUDE_DIR && eval "$(bash "$S/env.sh")" && echo "$OS|$GLOBAL_TRAPS|$GLOBAL_TRAPS_PRIVATE")|$(cd "$L/proj" && unset CLAUDE_DIR && export CLAUDE_CONFIG_DIR="$L/proj/.claude" && eval "$(bash "$S/env.sh")" && echo "$GLOBAL_TRAPS|$GLOBAL_TRAPS_PRIVATE")"
}

# ================================================================================================
# skip guard: global only, project only, both wired, copy present but unwired (fake HOME)
# ================================================================================================
group_skip() {
    FH="$TMP/fakehome"; mkdir -p "$FH/.claude/hooks"; cp "$S"/*.sh "$FH/.claude/hooks/"
    NH="$TMP/nohome"; mkdir -p "$NH"
    SG="$TMP/sg/proj"; mkdir -p "$SG/src" "$SG/.claude"; repo "$SG"
    sg() {  # sg <home> <hook path> <cwd>: exit code of blocking `git reset --hard` (2 = the hook ran)
        jstr "$3"; printf '{"cwd":%s,"tool_input":{"command":"git reset --hard"}}\n' "$_j" \
            | (cd "$3" && HOME="$1" bash "$2" >/dev/null 2>&1); echo $?
    }
    wire() { printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"bash \\"$CLAUDE_PROJECT_DIR/.claude/hooks/%s\\""}]}]}}\n' "$1" > "$SG/.claude/settings.json"; }
    # guards: skip_if_project_hook silencing the only guard there is (safety)
    check "skip: global only -> global runs" 2 "$(sg "$FH" "$FH/.claude/hooks/block_commands.sh" "$SG/src")"
    mkdir -p "$SG/.claude/hooks"; cp "$S"/*.sh "$SG/.claude/hooks/"; wire block_commands.sh
    git -C "$SG" worktree add -q "$TMP/sg/wt" -b wt 2>/dev/null
    # guards: a project wiring its own copy getting two guards (bit)
    check "skip: both wired -> global steps aside, from the checkout and from a worktree" "0|0" \
        "$(sg "$FH" "$FH/.claude/hooks/block_commands.sh" "$SG/src")|$(sg "$FH" "$FH/.claude/hooks/block_commands.sh" "$TMP/sg/wt")"
    # guards: the project copy skipping itself, leaving no guard (safety)
    check "skip: both wired -> project copy never skips itself" 2 "$(sg "$FH" "$SG/.claude/hooks/block_commands.sh" "$SG/src")"
    wire other.sh
    # guards: an unwired copy silencing the global guard (safety)
    check "skip: copy present but unwired -> global runs" 2 "$(sg "$FH" "$FH/.claude/hooks/block_commands.sh" "$SG/src")"
    mkdir -p "$SG/.claude/work/current"; printf '# Plan \342\200\224 #1 X\n' > "$SG/.claude/work/current/plan.md"
    printf '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"bash \\"$CLAUDE_PROJECT_DIR/.claude/hooks/session_start.sh\\""}]}]}}\n' > "$SG/.claude/settings.json"
    # guards: two briefs in a project that wires its own session_start (bit)
    check "skip: global session_start steps aside for a wired copy, which prints the brief" "|1" \
        "$(cd "$SG/src" && HOME="$FH" bash "$FH/.claude/hooks/session_start.sh" </dev/null)|$(has '^Task: #1 X$' "$(cd "$SG/src" && HOME="$FH" bash "$SG/.claude/hooks/session_start.sh" </dev/null)")"
    # The installed layout: ~/.claude/hooks is a symlink into the config repo.
    LH="$TMP/linkhome"; CR="$TMP/clone"; mkdir -p "$LH/.claude" "$CR/hooks"; cp "$S"/*.sh "$CR/hooks/"; repo "$CR"
    (cd "$LH/.claude" && link "$CR/hooks" hooks)
    touch "$CR/install.sh" "$CR/project.conf.example"; cp "$CFG/traps.md" "$CR/traps.md"
    # guards: CLAUDE_REPO taken from the link rather than the repo it points into (platform: ~/.claude/hooks is a link)
    # guards: a CLAUDE_CONFIG_DIR copy writing to the real config repo (bit)
    check "symlinked home: env.sh prints CLAUDE_REPO; with a CLAUDE_CONFIG_DIR copy env.sh and lib.sh name the copy" "$(tp "$CR")|CLAUDE_REPO='$(tp "$CFG")'|$CFG" \
        "$(cd "$TMP" && HOME="$LH" env -u CLAUDE_CONFIG_DIR bash "$LH/.claude/hooks/env.sh" | sed -n "s/^CLAUDE_REPO='\(.*\)'$/\1/p")|$(cd "$TMP" && HOME="$LH" CLAUDE_CONFIG_DIR="$CFG" bash "$LH/.claude/hooks/env.sh" | grep '^CLAUDE_REPO=')|$(cd "$TMP" && HOME="$LH" CLAUDE_CONFIG_DIR="$CFG" bash -c '. "$1/lib.sh"; echo "$CLAUDE_REPO"' _ "$S")"
    # Two config dirs: one whose hooks/ links into $CR, one with copied hooks; each is run under a HOME
    # with no ~/.claude, and the copy also under $LH, whose ~/.claude/hooks links into $CR.
    CD="$TMP/cdlink" CP="$TMP/cdcopy"; mkdir -p "$CD" "$CP/hooks"; link "$CR/hooks" "$CD/hooks"; cp "$S"/*.sh "$CP/hooks/"
    # guards: a project's own copy of the hooks reading no global traps (bit;
    # contract: session_brief.sh prints `Global traps: n of m`), while config_dir, which pulls and commits, still ignores the installed repo
    # guards: a private/rules/ file with no link in the config dir's rules/ going unreported, a linked one reported, or one the machine's
    # own file of its name keeps out listed as a link install.sh would make (contract: install.sh link_rules)
    # guards: an install made only under CLAUDE_CONFIG_DIR reading as no config repo, for its own hooks or a project's copy
    # (platform: the config dir's hooks/ is a link, and Git Bash resolves a C:\ path's .. before it); or a config dir with copied hooks naming the clone or reading its
    # traps, even where ~/.claude/hooks links into it (safety); four env.sh runs, one per hooks folder and HOME
    check "symlinked home, wired copy: env.sh and the brief read the installed repo's traps; config_dir stays empty; the brief names the private/rules file that is not linked, and apart the one the machine's own file keeps out; a CLAUDE_CONFIG_DIR whose hooks/ links into the clone names it and serves its traps, one with copied hooks names none and reads none" \
        "$(tp "$CR/traps.md")|$(tp "$LH/.claude/traps.local.md")|none|1|private/rules: 1 not linked (b.md); run install.sh; c.md not loaded, this machine has its own file of that name|$(tp "$CR")|$(tp "$CR/traps.md")|$(tp "$CR/traps.md")||||" \
        "$(cd "$SG/src" && eval "$(HOME="$LH" env -u CLAUDE_CONFIG_DIR bash "$SG/.claude/hooks/env.sh")" && echo "$GLOBAL_TRAPS|$GLOBAL_TRAPS_PRIVATE")|$(HOME="$LH" env -u CLAUDE_CONFIG_DIR bash -c '. "$1/lib.sh"; config_dir || echo none' _ "$SG/.claude/hooks")|$(mkdir -p "$CR/private/rules" "$LH/.claude/rules"; touch "$CR/private/rules/a.md" "$CR/private/rules/b.md" "$CR/private/rules/c.md" "$LH/.claude/rules/c.md"; link "$CR/private/rules/a.md" "$LH/.claude/rules/a.md"; o="$(cd "$SG/src" && HOME="$LH" env -u CLAUDE_CONFIG_DIR bash "$SG/.claude/hooks/session_start.sh" </dev/null)"; echo "$(has '^Global traps: 2 of 3 apply here$' "$o")|$(grep '^private/rules' <<<"$o")")|$(cd "$TMP" && eval "$(HOME="$NH" CLAUDE_CONFIG_DIR="$(win "$CD")" bash "$(win "$CD")/hooks/env.sh")" && echo "$CLAUDE_REPO|$GLOBAL_TRAPS")|$(cd "$SG/src" && eval "$(HOME="$NH" CLAUDE_CONFIG_DIR="$(win "$CD")" bash "$SG/.claude/hooks/env.sh")" && echo "$GLOBAL_TRAPS")|$(cd "$TMP" && eval "$(HOME="$NH" CLAUDE_CONFIG_DIR="$CP" bash "$CP/hooks/env.sh")" && echo "$CLAUDE_REPO|$GLOBAL_TRAPS")|$(cd "$TMP" && eval "$(HOME="$LH" CLAUDE_CONFIG_DIR="$CP" bash "$CP/hooks/env.sh")" && echo "$CLAUDE_REPO|$GLOBAL_TRAPS$GLOBAL_TRAPS_PRIVATE")"
    wire block_commands.sh
    # guards: the global hook's path compared without resolving the link (platform: ~/.claude/hooks is a link)
    check "symlinked home, wired copy: global via the link and via the physical path step aside" "0|0" \
        "$(sg "$LH" "$LH/.claude/hooks/block_commands.sh" "$SG/src")|$(sg "$LH" "$CR/hooks/block_commands.sh" "$SG/src")"
    # settings.json runs the hooks from ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks: with CLAUDE_CONFIG_DIR naming
    # a copy of the config repo and no ~/.claude at all, the copy's hooks step aside for a wired project.
    CC="$TMP/cfgcopy"; mkdir -p "$CC/hooks"; cp "$S"/*.sh "$CC/hooks/"; touch "$CC/install.sh" "$CC/project.conf.example"
    printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"bash \\"$CLAUDE_PROJECT_DIR/.claude/hooks/block_commands.sh\\""}]}],"SessionStart":[{"hooks":[{"type":"command","command":"bash \\"$CLAUDE_PROJECT_DIR/.claude/hooks/session_start.sh\\""}]}]}}\n' > "$SG/.claude/settings.json"
    # guards: two briefs or two guards under a config copy (bit)
    check "config copy: one brief from both session_starts, the project's" "1|1" \
        "$(cd "$SG/src" && { HOME="$NH" CLAUDE_CONFIG_DIR="$CC" bash "$CC/hooks/session_start.sh"; HOME="$NH" CLAUDE_CONFIG_DIR="$CC" bash "$SG/.claude/hooks/session_start.sh"; } </dev/null > "$TMP/two"; has '^--- \.claude/work ---$' "$(<"$TMP/two")")|$(has '^Task: #1 X$' "$(<"$TMP/two")")"
    check "config copy: its guard steps aside, unwired its own runs" "0|2" \
        "$(CLAUDE_CONFIG_DIR="$CC" sg "$NH" "$CC/hooks/block_commands.sh" "$SG/src")|$(wire other.sh; CLAUDE_CONFIG_DIR="$CC" sg "$NH" "$CC/hooks/block_commands.sh" "$SG/src")"
}

# ================================================================================================
# block_commands.sh
# ================================================================================================
BC="$S/block_commands.sh"
run_bc() {  # run_bc <cwd> <command> [hook args]: exit code; stdout in $TMP/out, stderr in $TMP/err; BC_AGENT=1 a subagent's call
    local cwd="$1" cmd="$2" c; shift 2
    jstr "$cwd"; c="$_j"; jstr "$cmd"
    printf '{"cwd":%s,"tool_name":"%s",%s"tool_input":{"command":%s}}\n' "$c" "${BC_TOOL:-Bash}" "${BC_AGENT:+\"agent_id\":\"a5f3e2\",\"agent_type\":\"general-purpose\",}" "$_j" \
        | bash "$BC" "$@" >"$TMP/out" 2>"$TMP/err"; echo $?
}
psh() { BC_TOOL=PowerShell run_bc "$(win "$1")" "$2" "${@:3}"; }   # psh <dir> <command>: a PowerShell event
asks() { [[ "$(<"$TMP/out")" == *'"permissionDecision":"ask"'* ]] && echo ask; }   # the hook prints its JSON by printf
notice() { "$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); h=d.get("hookSpecificOutput",{}); print(h.get("additionalContext","") if h.get("additionalContext")==d.get("systemMessage") else "differ", "permissionDecision" in h)' "$TMP/out" 2>/dev/null; }
fixture_bc() {  # P: an unmanaged dir with a commands.conf
    P="$TMP/bc"; mkdir -p "$P/.claude"
    printf 'BLOCK (^|[[:space:]])cargo[[:space:]]+run\nASK ${B}terraform[[:space:]]+destroy\n' > "$P/.claude/commands.conf"
}
bc() { run_bc "$(win "$P")" "$1"; }
gc() { run_bc "$(win "$1")" "$2" "${@:3}"; }
# rows <dir> < table: each `<want> [ps:|mon:|ag:]<command>` line run in <dir> as a Bash event, or with ps: a
# PowerShell one, with mon: a Monitor one and with ag: a subagent's Bash one, all at once, since each parse starts an interpreter. <NL> and <TAB> in a command
# stand for a newline and a tab, <ROOT> for the folder that holds hooks/, <TMP> for $TMP; a root: prefix before the others
# starts the hook in <ROOT>, so a relative path there finds a file; lines opening with # are skipped. Sets want and got to
# "<command>=<result>; " per line, the result being the exit code, then ask when the hook asks, deny
# when it refuses (then :rm when its hint names the scratch.sh beside the hook, :path when it says to
# write a temp path out, :user when it ends on what needs the user) or out when it printed anything else.
rows() {
    local d="$1" w c i forms=()
    want="" got=""
    while IFS= read -r c; do
        [[ -z "$c" || "$c" == '#'* ]] && continue
        w="${c%% *}"; c="${c#* }"; want+="$c=$w; "; forms+=("$c")
        c="${c//<NL>/$'\n'}"; c="${c//<TAB>/$'\t'}"; c=${c//<ROOT>/"$ROOT_DIR"}; c=${c//<TMP>/"$TMP"}
        (
            TMP="$TMP/row${#forms[@]}"; mkdir -p "$TMP"
            [[ "$c" == root:* ]] && { c="${c#root:}"; cd "$ROOT_DIR" || exit; }
            if [[ "$c" == ps:* ]]; then r="$(psh "$d" "${c#ps:}")"
            elif [[ "$c" == mon:* ]]; then r="$(BC_TOOL=Monitor gc "$d" "${c#mon:}")"
            elif [[ "$c" == ag:* ]]; then r="$(BC_AGENT=1 gc "$d" "${c#ag:}")"
            else r="$(gc "$d" "$c")"; fi
            o="$(<"$TMP/out")"
            if [[ "$o" == *'"permissionDecision":"deny"'* ]]; then
                r+=deny
                [[ "$o" =~ \`bash\ \\\"([^\`\"]*)\\\"\ rm\ \<path\> && "${BASH_REMATCH[1]}" -ef "$ROOT_DIR/skills/scratch.sh" ]] && r+=:rm
                [[ "$o" == *'Write a temp path out in full'* ]] && r+=:path
                [[ "$o" == *'needs the user. Do not do it another way; report it in your result."'* ]] && r+=:user
            elif [[ -n "$o" ]]; then
                [[ "$o" == *'"permissionDecision":"ask"'* ]] && r+=ask || r+=out
            fi
            printf '%s' "$r" > "$TMP/r"
        ) &
    done
    wait
    for i in "${!forms[@]}"; do
        got+="${forms[i]}=$(<"$TMP/row$((i + 1))/r"); "; rm -rf -- "$TMP/row$((i + 1))"
    done
}
fixture_managed() {  # $M/p on main with a 1-task branch; its .claude a repo of its own
    M="$TMP/git"; mkdir -p "$M"; git init -q "$M/p"; mkdir -p "$M/p/.claude"; git init -q "$M/p/.claude"
    echo 'BLOCK_MAIN=yes' > "$M/p/.claude/project.conf"
    git -C "$M/p" commit -q --allow-empty -m init; git -C "$M/p/.claude" commit -q --allow-empty -m init
    git -C "$M/p" branch 1-task
}

group_bc_rules() {
    fixture_bc
    # One hook run per row on the unmanaged dir $P, its conf a BLOCK (cargo run) and an ASK (terraform destroy).
    # guards: a global BLOCK rule lost (force push, clean, publish), or the conf's own BLOCK not parsed (safety; contract: the .claude/commands.conf format)
    # guards: a push, tree delete, discard, branch -D or destructive gh call running without a prompt (a delete also inside a double-quoted $(...)), a near miss or quoted text prompting, ASK outranking BLOCK, on Bash or PowerShell (safety; contract: Claude Code reads permissionDecision)
    # guards: a discard or branch -D in a real repo let through by the temp-repo exemption, or one in a temp repo still prompting (safety)
    # guards: a glob for all the temp root holds deleted without a prompt, or a named glob under it prompting in an unattended run (safety)
    # guards: a variable bound to a literal temp path by a top-level assignment (quoted, after ; or cd &&, built from another, from mktemp, beside a bash script or a quoted word case) or a relative delete after a literal cd into temp still prompting (bit), or one bound where its value or the dir can differ (after & or a skipped && step, behind ; after a step that can fail, holding a blank, set in a function or rebound, inside bash -c, changed by a DEBUG trap, a cd in a subshell) let through (safety)
    # guards: a quoted for-loop word or assignment value blocked when a script-running shell sits elsewhere in the command, and a shell or delete behind do, then or a spaced assignment going unread (safety)
    # guards: the splitter missing a separator, so an allowed segment carries a blocked one past the BLOCK list (bit); a +refspec push read as plain (safety); a quoted ; read as a separator (bit)
    # guards: an allowed command named in a trailing comment lifting the rules on the command before it (safety)
    # guards: the fast path broadened so it blocks every session, or letting through unparsed a word split by quotes, a PowerShell escape or a backslash-newline, or a delete on the line after a PowerShell path that ends in a backslash (safety; bit)
    # guards: a built subcommand word slipping past every rule (bit), or a variable used as data refused as one (bit)
    # guards: an option on a backslash-continued line, a character outside cp1252, a powershell, pwsh or cmd wrapper, a clustered push -f, clean --force, a delete behind a prefix, through find -delete, rmdir /s or bash -c from PowerShell, or gem push, pnpm, yarn or uv publish passing (bit)
    # guards: a clean with -n, PowerShell's rm -Force, git rm -r, or an option's value (gh -R, npm --prefix, pnpm --filter) read as a delete or a built subcommand (bit; contract: every skill passes gh -R "$TRACKER_REPO")
    # guards: a publish behind a workspace option, or behind one whose value is a substitution, passing the BLOCK rule, or pnpm's -w, which takes no value, read as taking the subcommand for one (safety)
    # guards: an ask in a subagent's call still landing on the user or passing, a block or a pass changed there, or its hint lost, naming a helper other than the one beside the hook, giving a delete's remedy without the line on what needs the user, or sending the agent to the user for a discard that a temp repo written out in full would pass (safety; contract: Claude Code sends agent_id in a subagent's hook input)
    # guards: the scratch.sh beside the hook asked about for a word of its arguments (a lone -delete asks behind any other script), or a real copy of it elsewhere, one run by another program, one whose name only ends in bash or by a relative path that finds it, a substitution or process substitution among the arguments or another step of the command passed along with it (safety)
    mkdir -p "$TMP/else/skills"; cp "$ROOT_DIR/skills/scratch.sh" "$TMP/else/skills/"
    rows "$P" <<'EOF'
2 git push --force origin main
2 ls; git clean -fd
2 cargo publish
2 cargo run --release
0ask git push origin main
0ask rm -fr /tmp/../x
0ask rm -rf /tmp/*
0 rm -rf /tmp/x*
0 rm -rf /tmp/x 2>/dev/null
0 cd /tmp && S="/tmp/x" && rm -rf "${S}/t" "$S" && git -C "$S" checkout -- .
0 S=/tmp/x; X="$S/n"; bash run.sh; rm -rf "$X"
0 ls | head -1; S=/tmp/x # scratch<NL>if true; then rm -rf "$S/t"; fi; echo "=== case a ==="
0ask false && S=/tmp/x; rm -rf "$S/t"
0ask f() { S=/; }; S=/tmp/x; f; rm -rf "$S/t"
0 X=$(mktemp -d) && cd /tmp/x && rm -rf "$X/t" ./build
0ask X=$(mktemp -d); rm -rf "$X/t"
0ask (cd /tmp/x) && rm -rf build
0ask cd /nope && S=/tmp/x; rm -rf "$S/t"
0ask S="/tmp/a b"; rm -rf $S/t
0ask S=/tmp/x & rm -rf "$S/t"
0ask S=/tmp/x; for S in /etc; do rm -rf "$S"; done
0ask S=/tmp/x; bash -c "rm -rf $S/t"
0ask S=/tmp/x; trap 'S=/srv' DEBUG; rm -rf "$S/t"
0ask S=/tmp/x; T=/srv; rm -rf "$T"
0 rm -f file
0ask git -C /srv/r checkout -- src
0 git -C /tmp/sb/r checkout -- f
0 git -C C:/Users/me/AppData/Local/Temp/sb/r branch -D x
0ask git -C /srv/r branch -D x
0 git restore --staged f
0ask git -C /srv/r branch -df x
0 git branch -d merged
0ask gh api -X DELETE repos/o/r
0 gh api repos/o/r
0 echo 'git branch -D x'
0ask terraform destroy
2 git branch -D x && git reset --hard
0ask ps:Remove-Item -Force -Recurse .\build
0 ps:Remove-Item $env:TEMP\x -Recurse
0ask ps:[System.IO.Directory]::Delete("C:\x", $true)
0ask ps:Get-ChildItem C:\x -Recurse | Remove-Item
0ask ps:git -C "C:\repo" restore f
0ask ps:git status; git.exe -C C:\repo branch -D x
0ask ps:gh pr merge 3
0 ps:Write-Output 'git branch -D x'
0ask git -C /srv/r checkout --force main
0ask git -C /srv/r switch --discard-changes main
0ask cmd //c rd //s //q build
0ask ps:cmd /c "rd /s /q build"
0 for c in 'rm -rf ./build' 'git push --force'; do echo "$c"; done; bash run.sh
0 CHOSE='git clean -fd' bash a.sh && bash b.sh
2 for b in x; do git push --force; done
2 X=1 git push --force
2 X='a b' bash -c 'git push --force'
2 for b in x; do bash -c 'git push --force'; done
0ask for b in x; do rm -rf ./build; done
2 git status && git push --force origin main
2 git status; git push -f origin x
2 git status & git push --force
2 git log -1<NL>git push --force-with-lease
2 git push origin +topic
0 git status -s -- "a; b"
0 git status
2 git push --force origin x # then git status
2 git pu''sh --f\orce origin x
2 ps:git re`set --hard
2 x=re; git ${x}set --hard
2 git "$x" --hard
2 ls<NL>git $x --hard
2 x=reset; git -C . $x --hard
2 git `echo reset` --hard
2 git $(echo reset) --hard
2 gh $'\x72elease' create v1
2 git $'\x72eset' --hard
2 ps:git $x --hard
0 git log --format="$f" -1; npm run "$x"
0 printf $'a\\n' > f; ls "${HOME}"
2 git reset \<NL>--hard
2 git pu\<NL>sh --force origin x
0ask rm \<NL>-rf build
0ask ps:cd C:\x\<NL>rm -r build
2 echo → && git reset --hard
2 powershell -NoProfile -Command "git reset --hard"
2 pwsh -c "git push --force"
2 cmd.exe /c "git reset --hard"
0ask ps:powershell -Command "Remove-Item -Recurse build"
2 git push -fu origin x
2 git clean --force -d
0 git clean -n -fd
0ask timeout 5 rm -rf build
0ask echo "$(rm -rf build)"
0ask wsl rm -rf build
0ask find build -name x -delete
0 find /tmp/x -delete
0ask rmdir build /s
0ask ps:bash -lc "rm -rf build"
0 ps:rm -Force f
0 git rm -r --cached x
2 gem push x.gem
2 pnpm publish
2 uv publish
0 gh -R "$TRACKER_REPO" issue list
0 npm --prefix "$dir" run build
0 pnpm --filter "$p" build
0 pnpm -w add "$pkg"
2 npm -w pkg publish
2 pnpm --filter "$(echo x)" publish
2 gh -R o/r "$sub" list
0deny:rm:path:user ag:timeout 5 rm -rf build
0deny:path:user ag:git -C /srv/r checkout -- src
0deny:user ag:git push origin main
2 ag:git push --force origin main
0 ag:rm -rf /tmp/x
0 ag:git status
0 bash <ROOT>/skills/scratch.sh -delete
0 ag:bash <ROOT>/skills/scratch.sh -delete
0 bash <ROOT>/skills/scratch.sh new /tmp/x/scratchpad y
0 ag:bash <ROOT>/skills/scratch.sh rm "$S/p1"
0ask bash <TMP>/else/skills/scratch.sh -delete
0deny:rm:path:user ag:bash <TMP>/else/skills/scratch.sh -delete
0ask sh <ROOT>/skills/scratch.sh -delete
0ask /tmp/x/bash <ROOT>/skills/scratch.sh -delete
0ask root:cd <ROOT> && bash skills/scratch.sh -delete
0ask bash <ROOT>/skills/scratch.sh -delete "$(ls)"
2 bash <ROOT>/skills/scratch.sh "$(git reset --hard)"
2 bash <ROOT>/skills/scratch.sh rm x <(git reset --hard)
0ask bash <ROOT>/skills/scratch.sh rm x; rm -rf build
EOF
    check "rules table: blocks, asks and allows on Bash and PowerShell, separators, the fast path, built words, wrappers and continuations" "$want" "$got"
    # guards: the ask's JSON shape or a reason dropped when two segments ask (safety; contract: Claude Code reads permissionDecision)
    # guards: a hooks folder copied without skills/ beside it sending an agent to a scratch.sh that is not there (safety)
    mkdir -p "$TMP/bare/hooks"; cp "$S/block_commands.sh" "$S/lib.sh" "$TMP/bare/hooks/"
    check "ask JSON: one prompt naming both segments, rc 0; a hook with no scratch.sh beside it refuses an agent's delete with the hint that names the user" \
        '0|{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"ASK: deletes a directory tree: rm -rf ./build\nASK: deletes a branch even if unmerged: git -C /srv/r branch -D x"}}|0|{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"ASK: deletes a directory tree: rm -rf build\nRefused, not asked, since an agent runs this. Write a temp path out in full, with no variable from an earlier call. Anything else needs the user. Do not do it another way; report it in your result."}}' \
        "$(bc 'rm -rf ./build; git -C /srv/r branch -D x')|$(<"$TMP/out")|$(BC="$TMP/bare/hooks/block_commands.sh" BC_AGENT=1 bc 'rm -rf build')|$(<"$TMP/out")"
    # guards: the hook blocking every command when no python starts (platform: find_python on Windows)
    # guards: a parser crash with an interpreter present allowing the command (bit)
    # guards: a parser crash in a subagent's call landing on the user as an ask (safety)
    mkdir -p "$TMP/nopy" "$TMP/badpy"
    for c in python3 python py; do
        printf '#!/bin/sh\nexit 1\n' > "$TMP/nopy/$c"; printf '#!/bin/sh\n[ "$2" = "import sys" ]\n' > "$TMP/badpy/$c"; chmod +x "$TMP/nopy/$c" "$TMP/badpy/$c"
    done
    check "no interpreter fails open; one that starts but fails the parse asks" "0|0ask|0deny" \
        "$(printf '{"cwd":"%s","tool_input":{"command":"git reset --hard"}}' "$P" | PATH="$TMP/nopy:$PATH" CLAUDE_CONFIG_DIR="$TMP/nopy" bash "$BC" >/dev/null 2>&1; echo $?)|$(printf '{"cwd":"%s","tool_input":{"command":"git reset --hard"}}' "$P" | PATH="$TMP/badpy:$PATH" CLAUDE_CONFIG_DIR="$TMP/badpy" bash "$BC" >"$TMP/out" 2>/dev/null; echo "$?$(asks)")|$(printf '{"cwd":"%s","agent_id":"a5f3e2","tool_input":{"command":"git reset --hard"}}' "$P" | PATH="$TMP/badpy:$PATH" CLAUDE_CONFIG_DIR="$TMP/badpy" bash "$BC" >"$TMP/out" 2>/dev/null; echo "$?$([[ "$(<"$TMP/out")" == *'"permissionDecision":"deny"'*'more plainly'*'needs the user'* ]] && echo deny)")"
    PYC="$CFG/.hook_python"
    rm -f "$PYC"; bc 'git reset --soft HEAD' >/dev/null; real_py="$(cat "$PYC" 2>/dev/null)"
    echo "$TMP/gone/python.exe" > "$PYC"
    # guards: a stale interpreter cache leaving no interpreter, so the guard fails open (safety; bit)
    check "interpreter cache: written after a parse, a path that is gone replaced" "yes|2|$real_py" \
        "$([[ -x "$real_py" ]] && echo yes)|$(bc 'git reset --hard')|$(cat "$PYC")"
    # An interpreter that starts only on a short command line, as Windows starts none on a long one.
    mkdir -p "$TMP/argpy"
    for c in python3 python py; do
        printf '#!/bin/sh\na="$*"; [ "${#a}" -lt 1000 ] || exit 1\nexec "%s" "$@"\n' "$real_py" > "$TMP/argpy/$c"; chmod +x "$TMP/argpy/$c"
    done
    # guards: the parser handed to the interpreter as an argument, which past the Windows limit starts no interpreter, so every parsed command asks; a hook run of its own, since it needs an interpreter of its own (platform: the Windows command-line limit)
    check "the parse runs on a short command line" "2" \
        "$(printf '{"cwd":"%s","tool_input":{"command":"git reset --hard"}}' "$P" | PATH="$TMP/argpy:$PATH" CLAUDE_CONFIG_DIR="$TMP/argpy" bash "$BC" >/dev/null 2>&1; echo $?)"
    # guards: the fast path letting an escaped letter in the JSON payload through unparsed, or a project BLOCK bypassed by it (safety; bit)
    # guards: project rules lost in a worktree session (safety: a session may work in a linked worktree, as /sub and /orchestrate do where they exist)
    FP="$TMP/fastconf"; mkdir -p "$FP/a/.claude" "$FP/b/.claude"; repo "$FP/c"; mkdir -p "$FP/c/.claude"
    printf 'BLOCK ${B}bash[[:space:]]+x\\.sh\n' > "$FP/a/.claude/commands.conf"
    printf 'BLOCK ^(l|L)s$\n' > "$FP/b/.claude/commands.conf"
    printf 'BLOCK ${B}deploy[[:space:]]+now\n' > "$FP/c/.claude/commands.conf"
    git -C "$FP/c" worktree add -q "$FP/c-wt" -b wt 2>/dev/null
    # The fifth run has a python that fails the parse, so an ask there means the fast path was left.
    # guards: a rule word in a field that never runs (a description) sending a harmless command through the parser (bit), or the drop of those fields taking command text that quotes such a key (safety)
    check "fast path: an escaped payload letter, a conf word (bash x.sh), a conf rule with no required word, a worktree's main conf" "2|2|2|2|0|2" \
        "$(printf '{"cwd":"%s","tool_input":{"command":"\\u0067it reset --hard"}}' "$P" | bash "$BC" >/dev/null 2>&1; echo $?)|$(run_bc "$(win "$FP/a")" 'bash x.sh')|$(run_bc "$(win "$FP/b")" 'ls')|$(run_bc "$(win "$FP/c-wt")" 'deploy now')|$(printf '{"cwd":"%s","tool_input":{"command":"ls","description":"List the API routes"}}' "$P" | PATH="$TMP/badpy:$PATH" CLAUDE_CONFIG_DIR="$TMP/badpy" bash "$BC" >"$TMP/out" 2>/dev/null; echo "$?$(asks)")|$(printf '{"cwd":"%s","tool_input":{"command":"echo \\"description\\":\\"x\\"; git push --force"}}' "$P" | bash "$BC" >/dev/null 2>&1; echo $?)"
}

group_bc_managed() {
    fixture_managed
    git -C "$M/p" worktree add -q "$M/.worktrees/p/2-wt" -b 2-wt 2>/dev/null
    mkdir -p "$CFG/skills"; cp -r "$ROOT_DIR/skills/comment-style" "$CFG/skills/"
    # guards: a commit on main getting through, or its BLOCKED: reason lost (safety; contract: Claude Code shows the model the stderr of a hook that exits 2)
    MP="$M/p"; [[ "$MP" == /tmp/* ]] && command -v cygpath >/dev/null 2>&1 && MP="$(cygpath -m "$MP")"
    # guards: the repo named at a /tmp path, which the Read tool resolves as C:/tmp (platform: /tmp is not C:/tmp)
    check "commit on main blocked, BLOCKED: on stderr, the repo as the file tools spell it" "2|1|1" "$(gc "$M/p" 'git commit -m x')|$(has '^BLOCKED: git commit -m x$' "$(<"$TMP/err")")|$(grep -cF "main is checked out in $MP." "$TMP/err")"
    # $M/p/.claude has a project.conf and no work/: a family root's shape: projects that share one root.
    repo "$M/p/kid"; repo "$TMP/free"
    # guards: a code repo with no .claude of its own losing the family root's BLOCK_MAIN (safety)
    # guards: a repo with no .claude above it taking the session project's BLOCK_MAIN (bit)
    check "family root: BLOCK_MAIN from the root's conf blocks a commit on main in a child repo; a repo outside every project is unmanaged" "2|0" \
        "$(gc "$M/p/kid" 'git commit -m x')|$(CLAUDE_PROJECT_DIR="$M/p" gc "$TMP/free" 'git commit -m x')"
    mkdir -p "$M/p/oneoff" "$TMP/lite-bare"
    printf '# Handoff\n' > "$M/p/oneoff/.claude-handoff.md"; printf '# Handoff\n' > "$TMP/lite-bare/.claude-handoff.md"
    # The first run resolves to the family root's .claude, so a work/ header or an error there shows in its whole output.
    # guards: a saved light-mode handoff the next session never hears of, or the brief erroring or printing a work/ header below a family root (contract: session_start.sh, lib.sh lite_brief, session_brief.sh is silent without work/; platform: a hook failing takes the session start with it)
    _lite_shown() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
    check "light mode: one line and nothing else below a family root and in a bare folder, exit 0" "0|Light-mode handoff saved in $(_lite_shown "$M/p/oneoff")/.claude-handoff.md: run /load to resume.|0|Light-mode handoff saved in $(_lite_shown "$TMP/lite-bare")/.claude-handoff.md: run /load to resume." "$(cd "$M/p/oneoff" && unset CLAUDE_DIR && bash "$S/session_start.sh" </dev/null >"$TMP/ss" 2>&1; echo $?)|$(<"$TMP/ss")|$(cd "$TMP/lite-bare" && unset CLAUDE_DIR && bash "$S/session_start.sh" </dev/null >"$TMP/ss" 2>&1; echo $?)|$(<"$TMP/ss")"
    # guards: a C:\ path in -C or a cd not converted, so the main check silently passes or a docs commit is refused (platform: Windows paths)
    # guards: a cd from a worktree back into the main checkout not tracked (safety)
    check "C:\ paths: commit via quoted -C blocked, cd into .claude allowed, cd from the worktree into main blocked" "2|0|2" \
        "$(gc "$TMP" "git -C \"$(win "$M/p")\" commit -m x")|$(gc "$TMP" "cd '$(win "$M/p/.claude")' && git commit -m x")|$(gc "$M/.worktrees/p/2-wt" "cd '$(win "$M/p")' && git commit -m x")"
    # guards: a switch to main in the same call, which is not checked out yet when the hook runs (bit)
    # guards: the conf not found through a worktree's .git file, so a push to main from it goes through (safety)
    # guards: a cd into a quoted path with a space or behind --, or a push that deletes or prunes remote branches, passing with a notice only (bit)
    # guards: cd - or popd read as a return to the session's dir whatever was left or pushed, across a subshell too, or past a cd in braces or behind then that goes unseen; or a cd into main behind then, or behind an empty array's () taken for a function's, not followed: so a commit in the main checkout passes as the worktree's (safety)
    # guards: a ref that is or opens with a quoted # read as a trailing comment, so the main behind it is no refspec (safety)
    mkdir -p "$M/p/a b"; printf 'BLOCK_MAIN=yes\nPUSH_WARN=notice\n' > "$M/p/.claude/project.conf"
    rows "$M/.worktrees/p/2-wt" <<EOF
2 git push origin '#x' main
2 git push origin '#' main
2 cd '$(win "$M/p")' && { cd .claude; } && cd - && git commit -m x
2 cd '$(win "$M/p")' && if true; then cd .claude; fi && cd - && git commit -m x
2 if true; then cd '$(win "$M/p")'; fi && git commit -m x
2 a=(); cd '$(win "$M/p")' && git commit -m x
2 git checkout main; git commit -m x
2 git switch main 2>&1 >/dev/null && git commit -m x
0 git checkout main -- f; git commit -m x
2 git push origin HEAD:main
2 cd "$(win "$M/p/a b")" && git commit -m x
2 cd -- '$(win "$M/p")' && git commit -m x
2 pushd '$(win "$M/p")' && cd .claude && cd - && pushd .claude && (true) && popd && git commit -m x
0out git push origin 2-wt
0ask git push origin --delete 1-task
0ask git push --prune origin
0ask git push origin :1-task
EOF
    echo 'BLOCK_MAIN=yes' > "$M/p/.claude/project.conf"
    check "worktree 2-wt under notice: a commit after a switch to main or a cd into main blocked, after a file checkout (no ask in a temp repo) not; a push to main; a deleting push asks" "$want" "$got"
    # guards: a push to main in each form push_to_main reads: bare, HEAD, explicit ref, refs/heads/master, --all, or a bare one whose redirection or trailing comment is counted as its refspec (safety)
    # guards: a -c or eval string not re-segmented for the git checks (bit)
    # guards: a topic push from main going through without the ask (contract: permissionDecision)
    # guards: a push to @ or to a ref built at run time, a commit or push in a repo built at run time, or a commit split by a continuation reaching main (bit)
    # guards: git behind a prefix word that takes arguments of its own not read as git, so the main guard never sees its push (safety)
    # guards: a commit judged in a dir the command has left again, after a popd or a cd inside a subshell, or never entered, by any statement of a function body not called, so one on main passes as the docs repo's (safety)
    # guards: a commit on the branch origin/HEAD names, which the skills merge into as main, passing because it is called neither main nor master (safety)
    git -C "$M/p/kid" checkout -q -b develop; git -C "$M/p/kid" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop
    rows "$M/p" <<'EOF'
2 git push
2 git push 2>&1
2 git push > /dev/null
2 git push # then git log
2 timeout 60 git push
2 git push -u origin HEAD
2 git push -u origin main
2 git push origin HEAD:refs/heads/master
2 git push --all origin
2 sh -c 'git status && git push origin HEAD'
2 eval "git push origin HEAD"
0ask git push origin 1-task
2 git push origin @
2 git push origin "$(git branch --show-current)"
2 cd "$WT" && git commit -m x
2 git -C "$(git rev-parse --show-toplevel)" push
2 git \<NL>commit -m x
2 pushd .claude && git commit -m d && popd && git commit -m c
2 (cd .claude && git commit -m d); git commit -m c
2 f() { cd .claude; true; cd .claude; }; git commit -m c
2 git -C kid commit -m x
EOF
    check "push forms on main: each blocked, inside sh -c and eval too, to @ or a ref built at run time, in a repo built at run time (the session's) and across a continuation; a topic push asks" "$want" "$got"
    # Under PUSH_WARN=notice: exit 0, no permission decision, the NOTICE as hook JSON: additionalContext
    # reaches the model (stderr on exit 0 reaches only the debug log), systemMessage the user.
    printf 'PUSH_WARN=notice\n' > "$M/p/.claude/project.conf"
    # guards: the NOTICE not reaching the model, or a decision added (bit; contract: hook JSON)
    check "notice: exit 0, NOTICE as additionalContext and systemMessage, no decision, nothing on stderr" "0|1|" \
        "$(gc "$M/p" 'git push origin 1-task')|$(has '^NOTICE: git push origin 1-task - .* False$' "$(notice)")|$(<"$TMP/err")"
    echo 'BLOCK_MAIN=yes' > "$M/p/.claude/project.conf"
    # A commit in a managed project: the comment audit's hit lines come back as additionalContext under a
    # one-line header, and the commit is never blocked for them.
    ctx() { "$PY" -c 'import json,sys; print(json.load(open(sys.argv[1]))["hookSpecificOutput"].get("additionalContext",""))' "$TMP/out" 2>/dev/null | tr -d '\r'; }
    AW="$M/.worktrees/p/2-wt"
    mkdir -p "$M/p/.claude/checks"
    # A canned hit for hit.py, so only slow.py meets the limit, however loaded the machine is.
    printf '#!/usr/bin/env bash\n[[ "$1" == slow.py ]] && exec sleep 10\nprintf "  [todo]\\n    2:# TODO later\\n"\n' > "$M/p/.claude/checks/comment_audit.sh"
    printf 'import os\n# TODO later\nx = 1\n' > "$AW/hit.py"; printf 'x = 1\n' > "$AW/slow.py"; git -C "$AW" add hit.py slow.py
    # guards: a commit blocked for its comments, or a file past the time limit silently dropped (bit; contract: the session reads the hits as additionalContext)
    check "audit: commit allowed, no decision; the header, the hit, then the timed-out file named" \
        "0|0|1|hit.py|1|not audited: slow.py (timeout)" \
        "$(AUDIT_SECS=1 gc "$AW" 'git commit -m x')|$(has '"permissionDecision"' "$(<"$TMP/out")")|$(a="$(ctx)"; echo "$(has '^COMMENT AUDIT ' "$(sed -n 1p <<<"$a")")|$(sed -n 2p <<<"$a")|$(has '^    2:# TODO later$' "$a")|$(tail -n 1 <<<"$a")")"
}

# The parse: commands.conf, CRLF, heredocs, quoted and script arguments.
group_bc_heredoc() {
    fixture_managed
    # commands.conf rules come before the built-in lists, first match deciding; ${B} is the word boundary.
    cat > "$M/p/.claude/commands.conf" <<'EOF'
# a shared project's rules
BLOCK ${B}cargo[[:space:]]+publish
ALLOW ${B}git[[:space:]]+push
WARN  ${B}npm[[:space:]]+version
BLOCK ${B}npm[[:space:]]+version
EOF
    # guards: commands.conf read after the built-in lists, or ${B} not expanded (bit)
    # guards: the conf loop not stopping at its first match, or a conf ALLOW lifting the main guard or matching inside a trailing comment (safety)
    rows "$M/p" <<'ROWS'
2 cargo publish --dry-run
0ask npm version patch
2 git push
2 git reset --hard # after git push
ROWS
    check "conf: BLOCK beats built-in ALLOW, first match decides (WARN before BLOCK), ALLOW does not lift the main guard" "$want" "$got"
    printf 'BLOCK ${B}make[[:space:]]+deploy\r\n# comment\r\n' > "$M/p/.claude/commands.conf"
    # guards: a CR left in a conf rule or value (platform: CRLF)
    check "CRLF: commands.conf still blocks, project.conf's BLOCK_MAIN=no read without CR" "2|0" \
        "$(gc "$M/p" 'make deploy')|$(printf 'BLOCK_MAIN=no\r\n' > "$M/p/.claude/project.conf"; rm "$M/p/.claude/commands.conf"; gc "$M/p" 'git commit -m x')"
    echo 'BLOCK_MAIN=yes' > "$M/p/.claude/project.conf"
    # Heredoc bodies are data, unless a shell or evaluator receives them or an
    # unquoted terminator lets them expand a substitution. A
    # script's arguments (`bash <script> <args...>`) are its data; only -c runs an argument as code.
    # guards: each row's reason is the # guards: line above it in the table (safety; bit)
    rows "$M/p" <<'ROWS'
# guards: a heredoc body read as commands, refusing a prose write (bit)
0 cat > p.conf <<'EOF'<NL>PUSH_WARN=ask  # ask: permission prompt on git push<NL>EOF
# guards: <<- not recognised, so its unterminated body swallows the command after it (safety)
2 cat <<-END<NL><TAB>git reset --hard<NL><TAB>END<NL>git reset --hard
# guards: a body fed to a shell or an evaluator treated as data (safety)
2 bash <<'EOF'<NL>git push origin main<NL>EOF
2 X=1 sh <<EOF<NL>git reset --hard<NL>EOF
2 cat <<EOF | bash<NL>git reset --hard<NL>EOF
2 sh -s x <<'EOF'<NL>git reset --hard<NL>EOF
2 bash -c 'cat' <<'EOF'<NL>git reset --hard<NL>EOF
2 eval "$(cat)" <<EOF<NL>git reset --hard<NL>EOF
# guards: the script-stdin branch lost, refusing the sweep's list.sh (bit)
0 bash "$SKILL_DIR/list.sh" <<'EOF'<NL>Trap: git reset --hard loses the work -> unanswered: record it<NL>Action: fix it; git push origin main later -> record it<NL>EOF
0 MODE='save' bash "$SKILL_DIR/list.sh" <<'EOF'<NL>Trap: git reset --hard loses the work -> unanswered: record it<NL>Action: fix it; git push origin main later -> record it<NL>EOF
# guards: stripping running past the terminator, dropping the rest of the << line, or opening at a quoted << (safety)
# guards: a terminator read otherwise than bash reads it (a word holding a colon, one glued to the ) of its $( ), the word of a here-string), or a body that never meets its terminator dropped, so the body swallows the commands after it (safety)
0ask cat > x <<EOF<NL>hi<NL>EOF<NL>git push origin 1-task
0ask cat > x <<EOF && git push origin 1-task<NL>hi<NL>EOF
2 echo "a <<EOF" && git reset --hard
2 cat <<EOF:1<NL>x<NL>EOF:1<NL>git reset --hard<NL>EOF
2 x=$(cat <<EOF<NL>hi<NL>EOF)<NL>git reset --hard<NL>EOF
2 cat <<<EOF<NL>git reset --hard<NL>EOF
2 echo "${x:-"<<EOF"}"<NL>git reset --hard
# guards: a heredoc in a "$(...)" read as quoted text, refusing a message that names a blocked command (bit)
0 gh pr create --body "$(cat <<'EOF'<NL>Refuse git push --force origin x<NL>EOF<NL>)"
# guards: a body under an unquoted terminator dropped, so its $(...) runs unseen (safety)
2 cat <<EOF<NL>$(git reset --hard)<NL>EOF
# guards: a quoted blocked phrase refused as a command (bit)
0 echo 'git reset --hard' > f
# guards: the data branch applied where a shell, eval or a trap runs the string, or across segments (safety)
2 bash -c 'git reset --hard'
2 printf 'git reset --hard' | sh
2 x='git reset --hard'; eval "$x"
2 trap 'git reset --hard' EXIT
2 echo 'note' && git reset --hard
# guards: a substitution inside double quotes taken as data (bit)
2 echo "$(git reset --hard)"
# guards: a script's arguments read as commands (bit)
0 sh ./x.sh git push --force
# guards: script-argument data spanning a separator, a substitution or a process substitution (also one in the script's place), or -c behind a redirection read as a script (safety)
2 bash run.sh; git reset --hard
2 bash run.sh "$(git reset --hard)"
2 bash run.sh x <(git reset --hard)
2 bash <(git reset --hard)
2 bash 2>/dev/null -c 'git reset --hard'
# guards: the word after an option cluster that ends in o, or a long option behind one dash, read as the script, so the -c string goes unjudged (safety)
2 bash -euo pipefail -c 'git reset --hard'
2 bash -login -c 'git reset --hard'
# guards: a shell behind a prefix word not opened, so its -c string or heredoc body passes unjudged (safety)
2 timeout 30 bash -c 'git reset --hard'
2 timeout 9 bash <<'EOF'<NL>git reset --hard<NL>EOF
# guards: a shell named in a quoted argument taken for one that reads the heredoc, refusing an issue body (bit)
0 gh issue create --title "x bash y" --body-file - <<'EOF'<NL>git reset --hard<NL>EOF
ROWS
    check "heredocs, quoted and script arguments: data allowed, anything a shell runs scanned" "$want" "$got"
}

# The parse: options before reset and clean, and the quoting and escape rules.
group_bc_quotes() {
    fixture_managed
    # guards: each row's reason is the # guards: line above it in the table (safety; bit)
    rows "$M/p" <<'ROWS'
# guards: the reset and clean rules missing an option before or after the flag (bit)
2 git reset -q --hard HEAD~1
2 git reset HEAD~1 --hard
2 git clean -q -fd
# guards: a backtick inside double quotes taken as data (safety)
2 echo "x `git reset --hard`"
# guards: the single-quote stand-in lost, refusing text (bit)
0 echo 'x `git reset --hard`'
0 echo '$(git reset --hard)'
# guards: an escaped quote, a quote in a comment or a nested quote opening a span that hides a live $(...) or a whole command (safety)
2 echo \'$(git reset --hard)\'
2 ls # don't<NL>echo $(git reset --hard) # won't
2 ls # it's<NL>git reset --hard # don't
2 echo "$(echo "a b's")" $(git reset --hard) "$(echo "'")"
2 echo "${x:-"it's"}" $(git reset --hard) "${x:-"'"}"
# guards: escape handling in double quotes lost, refusing text (bit)
0 echo "\`git reset --hard\`" "a \$(git reset --hard)"
# guards: an escaped backslash read as escaping what follows, or an escaped backtick hiding a real one (safety)
2 echo "x \\$(git reset --hard)"
2 echo "x \\`git reset --hard`"
2 echo "\`x" `git reset --hard`
# guards: text_span lost, so escaped substitutions outside quotes are refused (bit)
0 echo \`git reset --hard\` \$(git reset --hard)
# guards: a live substitution outside quotes not segmented, or text_span reaching past an escape, a separator or a ) (safety)
2 echo `git reset --hard`
2 echo $(git reset --hard)
2 echo \\$(git reset --hard)
2 echo \\`git reset --hard`
2 echo \`x `git reset --hard`
2 echo \`x; git reset --hard\`
2 echo \$(x) && git reset --hard
# guards: the single-quote stand-in surviving into a string bash -c runs, or arithmetic << eating a line (safety)
2 bash -c 'echo $(git reset --hard)'
2 x=$((1 << n))<NL>git reset --hard
ROWS
    check "quotes and escapes: reset and clean options, single and double quotes, escapes, bare substitutions" "$want" "$got"
}

# The parse: git's global options between `git` and the subcommand, and PowerShell events.
group_bc_gopts() {
    fixture_bc
    fixture_managed
    # guards: each row's reason is the # guards: line above it in the table (safety; bit)
    rows "$P" <<'ROWS'
# guards: a global option's value not skipped, so a rule never sees the subcommand (bit)
2 git -C . push --force origin x
2 git -c a.b=c push -f origin x
2 git --no-pager -p --no-replace-objects --exec-path=/x --literal-pathspecs --namespace=n --bare --glob-pathspecs --noglob-pathspecs --icase-pathspecs --no-optional-locks --paginate --html-path --man-path --info-path push --force origin x
2 git --git-dir=.git --work-tree=. push --force
2 git --git-dir .git push --force-with-lease
2 git -C . reset --hard
# guards: git reached through a prefix word rather than as the command word (safety)
2 xargs git -C . push --force
# guards: /usr/bin/git behind `command` rewritten by Git Bash into a Windows path, out of the rule's reach (platform: MSYS paths)
2 command /usr/bin/git -C . push --force
# guards: an unmanaged push behind -C falling through without the ask (contract: permissionDecision)
0ask git -C . push origin main
# guards: a PowerShell event not guarded, or its continuation, call operator or iex hiding git (safety; bit)
2 ps:git -C . push --force origin x
2 ps:git push `<NL>--force origin x
2 ps:& 'C:\Program Files\Git\cmd\git.exe' -C . push --force
2 ps:iex 'git reset --hard'
# guards: a Monitor event read other than as Bash, so a forced push runs as a monitor's command (safety)
2 mon:git push --force origin x
ROWS
    check "gopts, PowerShell and Monitor on an unmanaged dir: global options skipped, prefix words, /usr/bin/git, the -C ask" "$want" "$got"
    # guards: -C's dir not passed to the main guard (bit), or --git-dir and --work-tree not naming the repo it checks (safety)
    # guards: an unquoted C:\ path in PowerShell read with \ as an escape (platform: Windows paths)
    check "gopts managed: -C . push origin main, --git-dir/--work-tree commit, --git-dir alone commit, ps unquoted C:\ -C push" "2|2|2|2" \
        "$(gc "$M/p" 'git -C . push origin main')|$(gc "$M" 'git --git-dir=p/.git --work-tree=p commit -m x')|$(gc "$M" 'git --git-dir=p/.git commit -m x')|$(psh "$M" "git -C $(win "$M/p") push origin main")"
}

# ================================================================================================
# session_brief.sh
# ================================================================================================
group_brief() {
    fixture_multi
    brief() { (cd "$1" && unset CLAUDE_DIR && bash "$S/session_brief.sh" </dev/null 2>&1); }
    PB="$TMP/pb"; W="$PB/.claude/work"; mkdir -p "$W/current" "$W/parked/later" "$W/parked/plain"
    printf '# Plan \342\200\224 #1 Build it\n- [ ] a\n1. [ ] b\n* [~] c\n- [x] d\n' > "$W/current/plan.md"
    printf '**Blocked on:** a fix upstream. Resume with\n`/load later` when it lands.\n\n**Machine:** x - parked\n' > "$W/parked/later/handoff.md"
    printf 'Blocked on: the vendor ships 2.0.\n' > "$W/parked/plain/handoff.md"
    b="$(brief "$PB")"
    # guards: a wrapped Blocked on: cut short or run into the next field (bit)
    check "brief parked: wrapped line joined, stops at the next field" "1|0" \
        "$(has '^Parked: later \*\*Blocked on:\*\* a fix upstream. Resume with `/load later` when it lands.$' "$b")|$(has 'Machine' "$b")"
    # guards: the plain Blocked on: form not matching (bit)
    check "brief parked, plain Blocked on" 1 "$(has '^Parked: plain Blocked on: the vendor ships 2\.0\.$' "$b")"
    # guards: a numbered or starred task line left out of the brief's counts (bit)
    check "brief counts: dashed, numbered and starred task lines, open and unverified" \
        "Open [ ]: 2   Unverified [~]: 1" "$(grep '^Open \[' <<<"$b")"
    printf '# Private traps\n\n### <t>\n- Applies: all\n\n### Mine\n- Applies: all\n' > "$CFG/traps.local.md"
    loc="$(brief "$PB")"
    mkdir "$CFG/private"; printf '# Private traps\n\n### Ours\n- Applies: all\n\n### Nowhere\n- Applies: none\n' > "$CFG/private/traps.md"
    prv="$(brief "$PB")"
    rm -rf -- "$CFG/private" "$CFG/traps.local.md"; printf '# Traps\n\n### <the mistake it prevents>\n- Applies: all\n' > "$CFG/traps.md"
    # Three more brief runs: one per place the private file can be, and one over the template
    # alone, the only case here with no entry.
    # guards: the Applies: filter, a template counted, the private file left out of the count, or
    # traps.local.md read where the clone has private/ (contract: lib.sh global_traps_scan, which
    # skills/traps.sh prints for /load and the trap scripts read titles from); a count line for a
    # list with no entry, which a fresh install would print at every session start (bit)
    check "brief: global traps counted over the public file alone, then with traps.local.md, then with private/traps.md in its place; no line for a list with no entry" \
        "Global traps: 2 of 3 apply here|Global traps: 3 of 4 apply here|Global traps: 3 of 5 apply here|0" \
        "$(grep '^Global traps' <<<"$b")|$(grep '^Global traps' <<<"$loc")|$(grep '^Global traps' <<<"$prv")|$(has '^Global traps' "$(brief "$PB")")"

    SUBDOCS="$L/root/.claude"
    mkdir -p "$SUBDOCS/RepoB"
    printf '# Plan: Repo fix\n- [ ] a\n' > "$SUBDOCS/work/RepoA/current/plan.md"
    printf '# RepoB - handoff\n\n> **Status: work moved to the tracker**; see its open issues.\n> second line\n' > "$SUBDOCS/RepoB/HANDOFF.md"
    printf '# Issues\n\n### <what was noticed>\n- **Filed:** not yet\n\n### Filed one\n- **Filed:** #3\n' > "$SUBDOCS/work/issues.md"
    printf '# Traps\n\n### <template>\n' > "$SUBDOCS/work/traps.md"
    printf 'SUB_REPOS="RepoA RepoB"\nWORK_PER_REPO=yes\nISSUES=optional\n' > "$SUBDOCS/project.conf"
    # guards: a zero count printed twice, the `grep -c ... || echo 0` trap, or a template entry counted (bit)
    check "multi RepoA: zero unfiled issues and traps on one line, templates skipped" 1 "$(has '^Unfiled issues: 0   Traps: 0$' "$(brief "$L/root/RepoA")")"
    # guards: the HANDOFF.md fallback or its one-line quote (bit)
    check "multi RepoB: HANDOFF.md quoted, first line only" "1|0" \
        "$(b="$(brief "$L/root/RepoB")"; echo "$(has '^Current state: \.claude/RepoB/HANDOFF\.md: > \*\*Status: work moved to the tracker\*\*; see its open issues\.$' "$b")|$(has 'second line' "$b")")"

    fixture_shared
    SHDOCS="$G/shared/.claude"
    printf 'SUB_REPOS="RepoA RepoB"\nWORK_PER_REPO=yes\n' >> "$SHDOCS/project.conf"
    mkdir -p "$SHDOCS/work/bob/RepoA/current" "$SHDOCS/work/bob/RepoA/parked/old" "$SHDOCS/work/bob/RepoB/current" "$SHDOCS/work/alice/RepoA/parked/bare"
    printf '# Plan: Bob task\n' | tee "$SHDOCS/work/bob/RepoA/current/plan.md" > "$SHDOCS/work/bob/RepoB/current/plan.md"
    sb="$(brief "$G/shared")"
    # guards: another owner's work looked for beside the sub-repo folders, where the fixture keeps one plan, so a shared per-repo project never lists it (bit; a brief run of its own: no other case has a second owner or the per-repo shared layout);
    # the shell's error for a sub-repo with no HANDOFF.md, or a parked task with no handoff.md, printed into every session start (bit)
    check "brief at a shared per-repo root: another owner's plans and parked tasks counted over the sub-repos; a missing HANDOFF.md or parked handoff.md is no error line" "1|1|0" \
        "$(has '^Bob Brown: 2 current, 1 parked$' "$sb")|$(has '^Parked \(RepoA\): bare \(no blocker recorded\)$' "$sb")|$(has '(HANDOFF|handoff)\.md' "$sb")"
}

# ================================================================================================
# pull_main.sh and session_start.sh
# ================================================================================================
group_pull() {
    export PULL_SECS=60
    # The config repo as a clone of a bare origin on main, as the real one is.
    git init -q --bare "$TMP/cfg.git"; git -C "$CFG" init -q; git -C "$CFG" add -A; git -C "$CFG" commit -q -m traps
    git -C "$CFG" remote add origin "$TMP/cfg.git"; git -C "$CFG" push -q -u origin main 2>/dev/null
    # The marker file turns the config fast-forward on; every case below assumes it, except the one
    # block that takes it away. The config dir is the clone here, where git does not track the marker.
    : > "$CFG/auto-update"
    fixture_shared origins
    OTHER="$TMP/other"
    git clone -q "$G/code.git" "$OTHER/code" 2>/dev/null; git clone -q "$G/docs.git" "$OTHER/docs" 2>/dev/null
    git clone -q "$TMP/cfg.git" "$TMP/cfg2" 2>/dev/null
    push_new() { git -C "$1" commit -q --allow-empty -m "$2" && git -C "$1" push -q origin main 2>/dev/null; }
    # A FETCH_HEAD under 10 minutes old stands in for the config fetch, so each case that needs one ages it first.
    age_fetch() { [[ ! -f "$CFG/.git/FETCH_HEAD" ]] || touch -d '-11 minutes' "$CFG/.git/FETCH_HEAD"; }
    ss() { (cd "$1" && unset CLAUDE_DIR && bash "$S/session_start.sh" </dev/null 2>&1); }

    # Off main, with commits waiting on both origins.
    push_new "$OTHER/code" ahead; push_new "$TMP/cfg2" ahead; age_fetch
    git -C "$G/shared" checkout -q -b alice_topic; git -C "$CFG" checkout -q -b fixes
    code_main="$(git -C "$G/shared" rev-parse main)"; cfg_main="$(git -C "$CFG" rev-parse main)"
    out="$(ss "$G/shared")"
    # guards: pull_main moving a main the session is not on (safety: pull_main.sh never moves another branch)
    check "pull_main: code repo untouched off main" "$code_main" "$(git -C "$G/shared" rev-parse main)"
    # guards: --config moving the config repo while a branch is under test (safety)
    check "config repo off main: untouched and silent, the brief still runs" "$cfg_main|0|1" \
        "$(git -C "$CFG" rev-parse main)|$(has 'pull_main: the config repo' "$out")|$(has '^Task: Fixture task$' "$out")"
    git -C "$G/shared" checkout -q main; git -C "$CFG" checkout -q main

    # Diverged: the docs and the config repo each hold a commit their origin lacks.
    git -C "$G/shared/.claude" commit -q --allow-empty -m local-only; push_new "$OTHER/docs" theirs
    git -C "$CFG" commit -q --allow-empty -m local-only; push_new "$TMP/cfg2" theirs; age_fetch
    local_docs="$(git -C "$G/shared/.claude" rev-parse HEAD)"; local_cfg="$(git -C "$CFG" rev-parse HEAD)"
    out="$(ss "$G/shared")"
    # guards: ff-only replaced by a merge or a reset, losing local commits (safety)
    check "pull_main: diverged docs left alone, one line" "$local_docs|1" \
        "$(git -C "$G/shared/.claude" rev-parse HEAD)|$(has "^pull_main: \.claude has commits origin/main doesn't" "$out")"
    check "config repo: diverged left alone, one line" "$local_cfg|1" \
        "$(git -C "$CFG" rev-parse HEAD)|$(has "^pull_main: the config repo has commits origin/main doesn't" "$out")"
    git -C "$G/shared/.claude" reset -q --hard origin/main; git -C "$CFG" reset -q --hard origin/main

    # Unreachable origins, through a stand-in timeout that records its limit.
    for r in "$G/shared" "$G/shared/.claude" "$CFG"; do git -C "$r" remote set-url origin "$TMP/missing.git"; done; age_fetch
    FT="$TMP/faketimeout"; mkdir -p "$FT"
    printf '#!/bin/sh\necho "$1" >> "%s/args"\nshift\nexec "$@"\n' "$FT" > "$FT/timeout"; chmod +x "$FT/timeout"
    out="$(cd "$G/shared" && unset CLAUDE_DIR PULL_SECS && PATH="$FT:$PATH" bash "$S/session_start.sh" </dev/null 2>&1)"; rc=$?
    # guards: a dead or hung origin failing or stalling the session start: `timeout 8` dropped, or the || true or stderr redirect (bit)
    check "session_start, origins unreachable: exit 0, no pull line, the brief runs, both pulls bounded at 8 s" "0|0|1|8|8" \
        "$rc|$(has '^pull_main' "$out")|$(has '^Task: Fixture task$' "$out")|$(paste -sd'|' "$FT/args")"
    git -C "$G/shared" remote set-url origin "$G/code.git"; git -C "$G/shared/.claude" remote set-url origin "$G/docs.git"
    git -C "$CFG" remote set-url origin "$TMP/cfg.git"

    # Behind, with a dirty tracked file the incoming commit also changes: merge --ff-only refuses.
    D="$G/shared/.claude"
    echo a > "$D/d.md"; git -C "$D" add d.md; git -C "$D" commit -q -m d; git -C "$D" push -q origin main 2>/dev/null
    git -C "$OTHER/docs" pull -q 2>/dev/null; echo b > "$OTHER/docs/d.md"; git -C "$OTHER/docs" commit -q -am d2; git -C "$OTHER/docs" push -q origin main 2>/dev/null
    echo c > "$D/d.md"; before="$(git -C "$D" rev-parse HEAD)"
    out="$(ss "$G/shared")"
    # guards: the failed fast-forward silent, or a dirty checkout moved or overwritten (contract: hooks/lib.sh ff_only prints the fast-forward failed line; safety)
    check "pull_main: local changes in the way, HEAD unchanged, the fast-forward-failed line" "$before|c|1" \
        "$(git -C "$D" rev-parse HEAD)|$(<"$D/d.md")|$(has '^pull_main: \.claude is behind origin/main but the fast-forward failed \(local changes in the way\); pull by hand$' "$out")"
    git -C "$D" checkout -q -- d.md; git -C "$D" merge -q --ff-only origin/main

    # The config repo outside a project: with the marker, fast-forwarded in every session, project or not.
    push_new "$TMP/cfg2" ahead2; age_fetch
    out="$(cd "$TMP" && bash "$S/session_start.sh" </dev/null 2>&1)"
    # guards: the --config pull or its one line lost, or anything else printed outside a project (bit)
    check "config repo: fast-forwarded outside a project, one line and nothing else" \
        "$(git -C "$TMP/cfg.git" rev-parse main)|pull_main: the config repo fast-forwarded to $(git -C "$CFG" rev-parse --short HEAD)" "$(git -C "$CFG" rev-parse HEAD)|$out"
    push_new "$TMP/cfg2" fresh
    before="$(git -C "$CFG" rev-parse HEAD)"
    out="$(cd "$TMP" && bash "$S/session_start.sh" </dev/null 2>&1)"
    # guards: the FETCH_HEAD age check lost, so every session start pays the fetch (bit)
    check "config repo: FETCH_HEAD under 10 minutes old, no fetch" "$before|" "$(git -C "$CFG" rev-parse HEAD)|$out"

    # No marker, and a private/ folder in the clone, which is no switch: fetched and announced, never
    # moved. Then the marker, in $HOME/.claude as on an installed machine, fast-forwards.
    rm -f "$CFG/auto-update"; mkdir "$CFG/private"; push_new "$TMP/cfg2" second; age_fetch
    before="$(git -C "$CFG" rev-parse HEAD)"
    out="$(cd "$TMP" && bash "$S/session_start.sh" </dev/null 2>&1)"
    # guards: a clone without the marker moved to a release its owner did not take, a private/ folder alone taken as the opt-in, or the notice lost or miscounted (safety; contract: the commits-behind line; a run of its own: no other case is without the marker)
    check "no marker, a private/ folder alone: HEAD stays while origin is ahead, one notice with the count" "$before|config repo: 2 commits behind; pull when ready" \
        "$(git -C "$CFG" rev-parse HEAD)|$out"
    mkdir -p "$TMP/mh/.claude"; touch "$TMP/mh/.claude/auto-update"
    out="$(HOME="$TMP/mh" env -u CLAUDE_CONFIG_DIR bash "$S/pull_main.sh" --config "$CFG" 2>&1)"
    # guards: the marker looked for anywhere but the config dir, so an opted-in clone stops updating (contract: <config dir>/auto-update is the opt-in; a pull_main run of its own, with $HOME/.claude as the config dir)
    check "marker in the config dir: fast-forwarded, one line" \
        "$(git -C "$TMP/cfg.git" rev-parse main)|pull_main: the config repo fast-forwarded to $(git -C "$CFG" rev-parse --short HEAD)" "$(git -C "$CFG" rev-parse HEAD)|$out"
    rmdir "$CFG/private"; : > "$CFG/auto-update"

    # The config repo as the project too (a session in its clone): --config and the project pass
    # act on one checkout, so it gets one line, not one per pass.
    mkdir -p "$CFG/.claude/work"; repo "$CFG/.claude"; echo 'MACHINES=multi' > "$CFG/.claude/project.conf"
    push_new "$TMP/cfg2" again; age_fetch
    out="$(ss "$CFG")"
    # guards: pull_main.sh's skip of a code repo that is the config repo lost, so two pull lines print (bit)
    check "config repo as project: fast-forwarded, one line" \
        "$(git -C "$TMP/cfg.git" rev-parse main)|pull_main: the config repo fast-forwarded to $(git -C "$CFG" rev-parse --short HEAD)" \
        "$(git -C "$CFG" rev-parse HEAD)|$(grep '^pull_main' <<<"$out")"
    rm -rf -- "$CFG/.claude"
}

group_rest() {
    # settings.json (the hook wiring install.sh lays into the live file): each hook runs from ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks,
    # so a session pointed at a copy of this repo runs the copy's hooks, and the installed layout ~/.claude's.
    hookcmds="$("$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); print("\n".join(h["command"] for e in d["hooks"].values() for m in e for h in m["hooks"]))' "$ROOT_DIR/settings.json" | tr -d '\r')"
    guardmatch="$("$PY" -c 'import json,sys; d=json.load(open(sys.argv[1])); print("|".join(m.get("matcher","") for m in d["hooks"]["PreToolUse"] if any("block_commands.sh" in h["command"] for h in m["hooks"])))' "$ROOT_DIR/settings.json" | tr -d '\r')"
    # A project that keeps verbatim copies runs its own, from $CLAUDE_PROJECT_DIR/.claude/hooks.
    hookform='^bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/[a-z_]*\.sh"$'
    [[ "$(basename "$ROOT_DIR")" == .claude ]] && hookform='^"$CLAUDE_PROJECT_DIR/.claude/hooks/[a-z_]*\.sh"$'
    # guards: a hook command hard-coding ~/.claude, so a config copy runs the home hooks (bit)
    # guards: the guard's matcher losing Bash, Monitor or PowerShell, so that tool's commands skip block_commands.sh (safety)
    check "settings.json: every hook command names its hooks folder, the guard matches Bash, Monitor and PowerShell" "0|2|Bash Monitor PowerShell" \
        "$(grep -vc "$hookform" <<<"$hookcmds")|$(grep -c . <<<"$hookcmds")|$(tr '|' '\n' <<<"$guardmatch" | grep -xE 'Bash|Monitor|PowerShell' | sort -u | paste -sd' ')"

    [[ -f "$ROOT_DIR/githooks/pre-commit" ]] || return 0
    PC="$TMP/ascii/pc"; repo "$PC"
    pc() { (cd "$PC" && git add -A 2>/dev/null && bash "$ROOT_DIR/githooks/pre-commit" >"$TMP/pc.out" 2>&1; echo $?); }
    MID=$'\302\267'     # a middle dot
    b='\'
    { printf 'a %s b\n' "$MID"; printf 'x=$%s%sxe2%sx80%sx94%s\n' "'" "$b" "$b" "$b" "'"; } > "$PC/x.md"
    # guards: a separator pattern lost, raw or escaped (bit; platform: cp1252)
    check "pre-commit refuses a raw middle dot and an escaped em dash, listing both lines" "1|2" "$(pc)|$(has '^    x\.md:[12]:' "$(<"$TMP/pc.out")")"
    printf 'a\n' > "$PC/x.md"
    mkdir -p "$PC/private"
    printf 'echo own note\n' > "$PC/private/pre-commit"
    own="$(pc)|$(<"$TMP/pc.out")"
    printf 'echo nope\nexit 3\n' > "$PC/private/pre-commit"
    printf '{"permissions":{"allow":["Bash(ls)"]}}\n' | tee "$PC/settings.json" > "$PC/private/settings.json"
    # guards: a machine's permissions.allow committed into the shared settings.json or private/settings.json (safety);
    # a clone's own private/pre-commit not run, its output alone refusing a commit, or its failure not
    # refusing or its lines hidden (safety; contract: githooks/pre-commit joins that script's output
    # and exit status into its own; one more hook run, the only one here that passes)
    check "pre-commit refuses a staged settings.json and private/settings.json carrying permissions.allow, naming each; a private/pre-commit that exits 0 is shown and passes, one that fails refuses with its lines" "0|own note|1|1|1|1|1" \
        "$own|$(pc)|$(has '^  settings\.json carries permissions\.allow' "$(<"$TMP/pc.out")")|$(has '^  private/settings\.json carries permissions\.allow' "$(<"$TMP/pc.out")")|$(has '^  private/pre-commit \(exit 3\):$' "$(<"$TMP/pc.out")")|$(has '^    nope$' "$(<"$TMP/pc.out")")"
    rm -rf -- "$PC/settings.json" "$PC/private"
    # CR bytes, under this repo's .gitattributes: a CRLF file is LF in the index, CRLF in the working copy.
    cp "$ROOT_DIR/.gitattributes" "$PC/.gitattributes"; mkdir -p "$PC/hooks" "$PC/skills/x"
    printf '#!/bin/sh\r\necho hi\r\n' > "$PC/hooks/crlf.sh"
    # guards: the working-tree CR read dropped, so a CRLF hook stored as LF passes (bit; platform: CRLF)
    check "pre-commit refuses a CRLF hook that the index stores as LF" "1|0|1" \
        "$(pc)|$(git -C "$PC" cat-file blob :hooks/crlf.sh | tr -cd '\r' | wc -c | tr -d ' ')|$(has '^    hooks/crlf.sh$' "$(<"$TMP/pc.out")")"
    printf '#!/bin/sh\necho hi\n' > "$PC/hooks/crlf.sh"
    printf 'a\rb\n' > "$PC/skills/x/SKILL.md"; (cd "$PC" && git add -A 2>/dev/null); printf 'ab\n' > "$PC/skills/x/SKILL.md"
    # guards: the index check (`git grep --cached -P`) failing silently on a git without PCRE (bit)
    check "pre-commit refuses a lone CR staged and then edited out" 1 "$(cd "$PC" && bash "$ROOT_DIR/githooks/pre-commit" >/dev/null 2>&1; echo $?)"
}

read -ra groups <<<"${ONLY:-lib skip bc_rules bc_managed bc_heredoc bc_quotes bc_gopts brief pull rest}"
for g in "${groups[@]}"; do
    set -m
    (
        declare -F "group_$g" >/dev/null || { echo "FAIL no group named $g"; echo "0 1" > "$TOP/$g.counts"; exit 1; }
        # A .claude above the caller's cwd (a clone may have one) must not leak into "outside" cases.
        TMP="$TOP/$g"; mkdir -p "$TMP" && cd "$TMP" || exit 1
        make_cfg
        "group_$g"
        echo "$pass $fail" > "$TOP/$g.counts"
    ) > "$TOP/$g.out" 2>&1 &
    gpids+=("$!")
    set +m
done
wait
for g in "${groups[@]}"; do
    cat "$TOP/$g.out"
    if read -r p f < "$TOP/$g.counts" 2>/dev/null; then
        pass=$((pass + p)); fail=$((fail + f))
    else
        fail=$((fail + 1)); echo "FAIL group $g stopped before its last case"
    fi
done
echo
echo "passed=$pass failed=$fail"
[[ $fail -eq 0 ]]
