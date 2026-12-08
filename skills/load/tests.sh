#!/usr/bin/env bash
# Tests for the /load scripts (resolve, read, unpark, machine) and the shared task.sh, read.sh,
# traps.sh, env-lib.sh and scratch.sh against fixtures of every shape; sweep/tests.sh covers
# resolve.sh's verdicts.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
# A fake HOME whose .claude/hooks are the hooks under test, so the scripts resolve through them and
# the real ~/.claude is never consulted.
FH="$TMP/home"; mkdir -p "$FH/.claude/hooks"; cp "$S"/*.sh "$FH/.claude/hooks/"
# The script's inputs (SLUG, ISSUE, FAKE_GH_FAIL) go in as exports, not run_skill_env pairs, so the
# env.sh cache key stays one per fixture.
ld() {
    local d="$1" sc="$2" a pairs=(); shift 2
    (for a; do case "$a" in SLUG=*|ISSUE=*|FAKE_GH_FAIL=*) export "${a?}" ;; *) pairs+=("$a") ;; esac; done
     cd "$d" && run_skill_env load "$sc" HOME="$FH" CLAUDE_CONFIG_DIR= "${pairs[@]}")
}
shared() { local d="$1" sc="$2"; shift 2; (cd "$d" && run_skill_env . "$sc" HOME="$FH" CLAUDE_CONFIG_DIR= "$@"); }
# resolve.sh may print an instruction after its verdict, so STOP lines are matched by their start.
starts() { [[ "${2%%$'\n'*}" == "$1"* ]] && echo yes || echo no; }
task_lines() { sed -n '/^== task$/,$p' <<<"$1" | tail -n +2; }

# --- read.sh caps: short sections first, then 40-line tails; never a whole file
caps_section() {
B="$TMP/big"; proj "$B" 'PEOPLE=solo' 'TRACKER_CLI=none'
for i in $(seq 1 2000); do printf '## 2026-01-01: decision %04d, padded to fifty-odd bytes\n' "$i"; done > "$B/.claude/work/decisions.md"
{ printf '# Traps\n'; for i in $(seq 1 100); do printf '\n### Trap %03d\n- Applies: all\nbody line\n' "$i"; done; } > "$B/.claude/work/traps.md"
{ printf '# Collab\n\nAll items are closed (stale preamble).\n\n## Open\n'; printf '\n### 11. NOTE - item 11\nbody of 11\n'
  printf '\n### 12. NOTE - item 12\nbody\n\n*#12 - raised 2000-01-02 03:04 - A.*\n\n\nAnswered: yes - B\n'
  printf '\n### 13. NOTE - item 13\nbody\n\n*#13 \302\267 raised 2000-01-01 - A.*\n'; } > "$B/.claude/work/collab.md"
out="$(ld "$B" read SLUG= CLAUDE_CONFIG_DIR="$C")"
# guards: read.sh pulls a single-machine docs repo, so its first line is a pull line
# (contract: read.sh MACHINES=single)
check "read: no pull line with MACHINES=single, no task" "== task (none)" "$(head -1 <<<"$out")"
# guards: read.sh prints a whole file, or the tails before the counts, hiding counts and collab
# (bit)
check "read caps: output under 20000 bytes" yes "$([[ $(printf '%s' "$out" | wc -c) -lt 20000 ]] && echo yes)"
# guards: the cap note goes, or the head of decisions.md is printed instead of its tail
# (bit | contract: load SKILL.md report)
check "read caps: decisions tail header, the command for the rest, the last decision not the first" "== work/decisions.md (last 40 lines)
(1960 earlier lines: grep -n '^## ' work/decisions.md, then read the entry)
1 0" "$(grep -A1 '^== work/decisions.md' <<<"$out"; echo "$(has 'decision 2000,' "$out") $(has 'decision 0001,' "$out")")"
# guards: collab.md printed whole, its stale preamble misleading the session, or a reply after the
# raised line missed (bit)
check "read caps: collab as its ### headings, each raised item marked by its reply" "== work/collab.md (### headings)
7:### 11. NOTE - item 11
10:### 12. NOTE - item 12 -> reply at line 16
18:### 13. NOTE - item 13 -> no reply" "$(sed -n '/^== work\/collab.md/,/^== work\/decisions/p' <<<"$out" | sed '$d')"

}

# --- a light-mode handoff: read back in a bare folder, ignored once a full setup serves it
lite_section() {
P="$TMP/lw"; mkdir -p "$P"; printf '# Handoff\r\n\r\n## Start here\r\nrun it\r\n' > "$P/.claude-handoff.md"
before="$(ls -A "$P")"; out="$(ld "$P" resolve)"
proj "$TMP/lf" 'PEOPLE=solo' 'TRACKER_CLI=none'; printf 'stale\n' > "$TMP/lf/.claude-handoff.md"
out2="$(ld "$TMP/lf" resolve)"
# guards: /load loses the file or leaves CRs in it, writes in the folder, or reads a stale handoff over a full setup (contract: load/SKILL.md LITE and IGNORED lines)
check "lite load: prints the file's date and the file without CRs, writes nothing; a full setup ignores it" "LITE: file=$TT/lw/.claude-handoff.md|== .claude-handoff.md|modified: $(date '+%Y-%m-%d') <time>|# Handoff||## Start here|run it|$before|IGNORED: $TT/lf/.claude-handoff.md: this folder has a full setup now, so this light-mode handoff is not read|== task|(none)" "$(sed 2d <<<"$out" | sed -E 's/^(modified: [0-9-]{10}) [0-9:]{5}$/\1 <time>/' | paste -sd'|')|$(ls -A "$P")|$(sed 1d <<<"$out2" | paste -sd'|')"
}

# --- MACHINES=multi with a docs origin: read.sh pulls first; unpark.sh pushes
pull_section() {
M="$TMP/mm"; proj "$M" 'PEOPLE=solo' 'TRACKER_CLI=none' 'MACHINES=multi'
git init -q --bare "$TMP/mm-docs.git"; git -C "$M/.claude" remote add origin "$TMP/mm-docs.git"; git -C "$M/.claude" push -q -u origin main
git clone -q "$TMP/mm-docs.git" "$TMP/mm-other"
mkdir -p "$TMP/mm-other/work"; printf '# Decisions\n' > "$TMP/mm-other/work/decisions.md"; git -C "$TMP/mm-other" add -A; git -C "$TMP/mm-other" commit -q -m "other machine"; git -C "$TMP/mm-other" push -q origin main
out="$(ld "$M" read SLUG=)"
# guards: no pull, or the pull after the reads, so another machine's push is missed (bit |
# contract: load SKILL.md step 2)
check "pull: fast-forwarded, then the pulled file is read" "pull: fast-forwarded to $(git -C "$TMP/mm-other" rev-parse --short HEAD)|1" "$(head -1 <<<"$out")|$(has '^# Decisions$' "$out")"
mkdir -p "$M/.claude/work/parked/eps"; printf '# Plan: eps\n' > "$M/.claude/work/parked/eps/plan.md"
git -C "$M/.claude" add -A; git -C "$M/.claude" commit -q -m "park eps"; git -C "$M/.claude" push -q origin main
# guards: the unpark is not pushed, or pushed before the pull (bit |
# contract: load SKILL.md unpark step)
check "unpark origin: pull, unpark, push, in that order, and the origin has it" "pull: up to date
UNPARKED, committed
pushed
== task # Plan: eps
Unpark eps" "$(ld "$M" read SLUG=eps | head -4; git -C "$TMP/mm-docs.git" log -1 --format=%s main)"
mkdir -p "$M/.claude/work/parked/zeta"; printf '# Plan: zeta\n' > "$M/.claude/work/parked/zeta/plan.md"; rm "$M/.claude/work/current/plan.md"
git -C "$M/.claude" add -A; git -C "$M/.claude" commit -q -m "park zeta"; git -C "$M/.claude" push -q origin main
git -C "$M/.claude" remote set-url --push origin "$TMP/missing.git"
out="$(ld "$M" unpark SLUG=zeta)"
# guards: not pushed: loses its reason, or the commit is dropped with the push (contract: load
# SKILL.md unpark step)
check "unpark origin: a failed push says why, committed anyway" "yes Unpark zeta" "$([[ "$(sed -n 2p <<<"$out")" == "not pushed: "?* ]] && echo yes) $(git -C "$M/.claude" log -1 --format=%s)"
git -C "$M/.claude" remote set-url --push origin "$TMP/mm-docs.git"; git -C "$M/.claude" push -q origin main
printf 'x\n' > "$TMP/mm-other/x"; git -C "$TMP/mm-other" pull -q --ff-only; git -C "$TMP/mm-other" add x; git -C "$TMP/mm-other" commit -q -m "other side"; git -C "$TMP/mm-other" push -q origin main
printf 'y\n' > "$M/.claude/y"; git -C "$M/.claude" add y; git -C "$M/.claude" commit -q -m "this side"
mkdir -p "$M/.claude/work/parked/eta"; printf '# Plan: eta\n' > "$M/.claude/work/parked/eta/plan.md"; rm -f "$M/.claude/work/current/plan.md"
git -C "$M/.claude" add -A; git -C "$M/.claude" commit -q -m "park eta"
out="$(ld "$M" read SLUG=eta; echo "rc=$?")"
# guards: an unpark lands on a stale docs tree after a failed pull (bit | safety)
check "pull failed: says why, the unpark refused, rc 1, eta still parked, no unpark commit" "yes
UNPARK FAILED: eta stays parked: the docs pull failed, so another machine's last push may be missing here
rc=1
yes park eta" "$([[ "$(head -1 <<<"$out")" == "pull: failed ("?*")" ]] && echo yes)
$(sed -n '2,$p' <<<"$out")
$([[ -f "$M/.claude/work/parked/eta/plan.md" ]] && echo yes) $(git -C "$M/.claude" log -1 --format=%s)"
git -C "$M/.claude" switch -q -c side
printf '*.log\n' >> "$M/.claude/.git/info/exclude"; printf 'log\n' > "$M/.claude/work/current/run.log"
side="$(ld "$M" unpark SLUG=eta LEFTOVERS=park | sed -n 3p)"
git -C "$M/.claude" rm -q -r work/current; git -C "$M/.claude" commit -q -m "clear current"
mkdir -p "$M/.claude/work/parked/iota"; printf '# Plan: iota\n' > "$M/.claude/work/parked/iota/plan.md"
printf '# Handoff\n\n**Machine:** box - parked 2026-11-18 10:00 - abc1234\n\n**Blocked on:** #9\n' > "$M/.claude/work/parked/iota/handoff.md"
git -C "$M/.claude" add -A; git -C "$M/.claude" commit -q -m "park iota"
printf '#!/bin/sh\necho "hook says no" >&2\nexit 1\n' > "$M/.claude/.git/hooks/pre-commit"; chmod +x "$M/.claude/.git/hooks/pre-commit"
out="$(ld "$M" unpark SLUG=iota; echo "rc=$?")"; rm "$M/.claude/.git/hooks/pre-commit"
# guards: an unpark pushed from a branch another machine never reads (bit);
# or leftovers the docs repo ignores, with nothing to stage, fail the commit's pathspec and so
# every unpark over them (bit);
# or a failed commit leaves the task half moved, staged and unstamped,
# so a rerun finds no parked task (safety)
check "unpark: off main not pushed; a refused commit rolls back to parked, stamp and index as before" \
    "not pushed: on side, not main|UNPARK FAILED: iota: the commit (hook says no) failed; rolled back, so iota is parked as before|rc=1|yes no|**Blocked on:** #9|" \
    "$side|$(paste -sd'|' <<<"$out")|$([[ -f "$M/.claude/work/parked/iota/plan.md" ]] && echo yes || echo no) $([[ -e "$M/.claude/work/current/plan.md" ]] && echo yes || echo no)|$(grep '^\*\*Blocked on' "$M/.claude/work/parked/iota/handoff.md")|$(git -C "$M/.claude" status --short -- work)"
}

# --- read.sh from a linked worktree, and the plan branch's worktree from the main checkout
worktree_section() {
# guards (this block): read.sh reports only the main checkout and misses a worktree's or a plan
# branch's changes and markers (bit)
WP="$TMP/wtp"; proj "$WP" 'PEOPLE=solo' 'TRACKER_CLI=none'
printf 'f\n' > "$WP/f"; git -C "$WP" add f; git -C "$WP" commit -q -m f
git -C "$WP" worktree add -q -b 5-feat "$TMP/wtp-wt"
printf 'changed\n' >> "$TMP/wtp-wt/f"; printf '// TEMPORARY (until 5 lands)\n' > "$TMP/wtp-wt/tmp.rs"; git -C "$TMP/wtp-wt" add tmp.rs
out="$(ld "$TMP/wtp-wt" read SLUG=)"
check "worktree: the main checkout still listed, then its own section, branch and status" "1
== $TT/wtp-wt (5-feat)
 M f
A  tmp.rs" "$(has "^== $TT/wtp \(main\)$" "$out"; grep -A2 "^== $TT/wtp-wt (5-feat)$" <<<"$out")"
check "worktree: its markers" "-- $TT/wtp-wt
tmp.rs:1:// TEMPORARY (until 5 lands)" "$(sed -n '/^== TEMPORARY markers$/,/^== docs repo status$/p' <<<"$out" | sed '1d;$d')"
printf '# Plan: #5 Feat\n\n## Tasks\n- [ ] Create branch `5-feat`\n' > "$WP/.claude/work/current/plan.md"
check "worktree: from the main checkout, the plan branch's worktree" 1 "$(has "^== $TT/wtp-wt \(5-feat\)$" "$(ld "$WP" read SLUG=)")"
git -C "$WP" branch 6-x; git -C "$WP" worktree add -q "$TMP/wtp-6" 6-x
printf 'TEMPORARY (6)\n' > "$TMP/wtp-6/m.rs"; git -C "$TMP/wtp-6" add m.rs; git -C "$TMP/wtp-6" commit -q -m m
# The folder is deleted behind git's back: git still lists the worktree, and its branch is read all the same.
rm -r "$TMP/wtp-6"
printf '# Plan: #6 X\n\n## Tasks\n- [ ] Create branch `6-x`\n' > "$WP/.claude/work/current/plan.md"
check "worktree: a plan branch with no worktree, markers grepped on the branch" "-- $TT/wtp (branch 6-x, committed)
6-x:m.rs:1:TEMPORARY (6)" "$(sed -n '/^== TEMPORARY markers$/,/^== docs repo status$/p' <<<"$(ld "$WP" read SLUG=)" | sed '1d;$d')"

}

# --- env-lib.sh: where env.sh comes from, once per process, not exported, and the NO ENV stop
envlib_section() {
# Each fake env.sh names itself in ENV_FROM and counts its runs, so a test sees which one ran and how often.
EL="$TMP/el"; mkdir -p "$EL/bare" "$EL/nohooks" "$EL/nohome" "$EL/proj/sub"
mkenv() { mkdir -p "$1"; printf 'echo x >> "%s/count"\necho "ENV_FROM=%s"\n' "$EL" "$2" > "$1/env.sh"; }
mkenv "$EL/cfg/hooks" cfg; mkenv "$EL/home/.claude/hooks" home; mkenv "$EL/proj/.claude/hooks" walk
cat > "$EL/probe.sh" <<'EOF'
. "$EL_ROOT/skills/env-lib.sh"
echo "from=${ENV_FROM:-} env=$env_path lib=$lib_path"
bash -c 'echo "child=${ENV_FROM-unset} ${env_path-unset}"'
EOF
cat > "$EL/twice.sh" <<'EOF'
. "$EL_ROOT/skills/env-lib.sh"
. "$EL_ROOT/skills/env-lib.sh"
env_run "$EL/inner.sh"
( cd "$EL/proj" && . "$EL_ROOT/skills/env-lib.sh" )
EOF
printf '. "$EL_ROOT/skills/env-lib.sh"\necho "inner=$ENV_FROM"\n' > "$EL/inner.sh"
pr() { local d="$1" sc="$2"; shift 2; rm -f "$EL/count"; (cd "$d" && env EL="$EL" EL_ROOT="$ROOT_DIR" "$@" bash "$EL/$sc.sh" 2>&1); }
runs() { [[ -f "$EL/count" ]] && wc -l < "$EL/count" | tr -d ' ' || echo 0; }
out="$(pr "$EL/proj/sub" probe HOME="$EL/home" CLAUDE_CONFIG_DIR="$EL/cfg")"
# guards: a CLAUDE_CONFIG_DIR copy reads the real ~/.claude (bit)
check "env-lib: CLAUDE_CONFIG_DIR wins over HOME and the walk" "from=cfg env=$EL/cfg/hooks/env.sh lib=$EL/cfg/hooks/lib.sh" "$(sed -n 1p <<<"$out")"
# guards: set -a returns and project commands see env.sh's keys (bit)
check "env-lib: the keys and env_path stay out of child processes" "child=unset unset" "$(sed -n 2p <<<"$out")"
# guards: a project's shipped copy is not found and every skill there prints NO ENV (bit)
check "env-lib: neither, the walk finds the project's copy" "from=walk env=$EL/proj/.claude/hooks/env.sh lib=$EL/proj/.claude/hooks/lib.sh" "$(pr "$EL/proj/sub" probe HOME="$EL/nohome" CLAUDE_CONFIG_DIR= | sed -n 1p)"
# guards: a stale environment is reused for another directory, so a commit goes to another
# project's docs repo; or a second sourcing or env_run evaluates env.sh again (safety)
check "env-lib: one evaluation per directory, env_run reuses it, another directory evaluates again" "inner=home|2" "$(pr "$EL/proj/sub" twice HOME="$EL/home" CLAUDE_CONFIG_DIR=)|$(runs)"
out="$(pr "$EL/bare" probe HOME="$EL/nohome" CLAUDE_CONFIG_DIR=; echo "rc=$?")"
# guards: NO ENV goes, or the script carries on without an environment (contract: load SKILL.md
# step 0)
check "env-lib: no env.sh anywhere prints NO ENV and its instruction, exit 1, nothing after" "NO ENV: neither ~/.claude/hooks/env.sh nor a .claude/hooks/env.sh above $EL/bare|Nothing can be resolved without env.sh: stop, report this line and make no change and no gh call.|rc=1" "$(paste -sd'|' <<<"$out")"
# guards: soft callers exit before their own handling (contract: check/run.sh, and sub/start.sh and
# generate-artifact/index.sh where those skills exist)
check "env-lib: env_soft=1 goes on with env_path empty" "from= env= lib=" "$(pr "$EL/bare" probe HOME="$EL/nohome" CLAUDE_CONFIG_DIR= env_soft=1 | sed -n 1p)"
# guards: a script hard-codes the real home's env.sh again (bit)
check "env-lib: no script outside the loader names \$HOME/.claude/hooks/env.sh" "" \
    "$(grep -rln '\$HOME/\.claude/hooks/env\.sh' "$ROOT_DIR/skills" | grep -v -e '/env-lib\.sh$' -e '/tests\.sh$' | paste -sd' ')"
}

C="$TMP/cfg"; mkdir -p "$C"; : > "$C/install.sh"; : > "$C/project.conf.example"
printf '# Traps\n\n### <template>\n- Applies: all\n\n### Everywhere\n- Applies: all\n\n### Here\n- Applies: %s\n\n### Elsewhere\n- Applies: nowhere\n' "$(os_name)" > "$C/traps.md"

# --- read.sh on a shared project: another owner's pushed branches and open pull requests
shared_section() {
printf 'test@example.com\talice\tAlice A\n' > "$TMP/shared/.claude/work/owners.txt"
env_forget
# guards: the NO WORK DIR case stops naming the owner (bit | contract: load SKILL.md)
check "task: NO WORK DIR names the owner who started nothing" "NO WORK DIR: $TT/shared/.claude/work/alice: the owner Alice A has not started a task here yet" "$(shared "$TMP/shared" task)"
printf 'bob@example.com\tbob\tBob B\n' >> "$TMP/shared/.claude/work/owners.txt"
printf 'PEOPLE=shared\nTRACKER_CLI=gh\nTRACKER_REPO=acme/x\nBRANCH_PATTERN="<owner>_<slug>"\n' > "$TMP/shared/.claude/project.conf"; env_forget
git init -q --bare "$TMP/shared.git"; git -C "$TMP/shared" remote add origin "$TMP/shared.git"
for b in main bob_probe alice_mine other; do git -C "$TMP/shared" push -q origin "main:refs/heads/$b"; done
mkdir -p "$TMP/ldbin"
cat > "$TMP/ldbin/gh" <<'EOF'
#!/usr/bin/env bash
[[ -n "${FAKE_GH_FAIL:-}" && "$1 $2" == "pr list" ]] && { echo "HTTP 401: Bad credentials" >&2; exit 1; }
[[ "$1 $2 $3 $4" == "pr list -R acme/x" ]] && printf '9002\tbob_probe\tbob\tProbe\n9003\talice_mine\talice\tMine\n9004\tfix\tbob\tFix\n'
exit 0
EOF
chmod +x "$TMP/ldbin/gh"
# guards: /load misses a collaborator's pushed branch or open pull request, or lists this owner's
# as theirs (bit | contract: load SKILL.md step 2)
check "read shared: another owner's remote branch and open PRs, one line each, not this owner's" "== collaborators
branch bob_probe (Bob B) in $TT/shared
pr #9002 bob_probe by bob (Bob B) in acme/x: Probe
pr #9004 fix by bob (Bob B) in acme/x: Fix" "$(sed -n '/^== collaborators$/,/^== /p' <<<"$(ld "$TMP/shared" read SLUG= PATH="$TMP/ldbin:$PATH")" | sed '$d')"
# guards: a failing gh drops the pull requests silently, so the report reads as none (contract: load
# SKILL.md step 2)
check "read shared: a failing gh says so in one line" "pull requests: acme/x: gh failed (HTTP 401: Bad credentials)" "$(grep '^pull requests: ' <<<"$(ld "$TMP/shared" read SLUG= PATH="$TMP/ldbin:$PATH" FAKE_GH_FAIL=1)")"
printf 'PEOPLE=shared\nTRACKER_CLI=gh\nTRACKER_REPO=acme/x\nBRANCH_PATTERN="<n>-<slug>"\n' > "$TMP/shared/.claude/project.conf"; env_forget
# guards: an owner with no branch prefix loses the name from every pull request line, the empty
# field merged away by a read split on tabs; one more run, since the prefix is empty only under a
# BRANCH_PATTERN without <owner> (platform: a bash read with IFS set to tab merges empty TSV fields)
check "read shared: a BRANCH_PATTERN naming no owner still names the owner of a pull request" "branches: not read (BRANCH_PATTERN '<n>-<slug>' names no <owner>)
pr #9002 bob_probe by bob (Bob B) in acme/x: Probe
pr #9004 fix by bob (Bob B) in acme/x: Fix" "$(sed -n '/^== collaborators$/,/^== /p' <<<"$(ld "$TMP/shared" read SLUG= PATH="$TMP/ldbin:$PATH")" | sed '1d;$d')"
}

# --- a sub-repo project's per-repo root: every script stops there; RepoB has no origin
root_section() {
# Sub-repo shape: root/.claude, RepoA and RepoB with .claude -> ../.claude
R="$TMP/root"; mkdir -p "$R/.claude/work/RepoA/current" "$R/RepoA" "$R/RepoB"
repo "$R/.claude"; repo "$R/RepoA"; repo "$R/RepoB"
(cd "$R/RepoA" && link ../.claude .claude); (cd "$R/RepoB" && link ../.claude .claude)
printf 'SUB_REPOS="RepoA RepoB"\nWORK_PER_REPO=yes\nTRACKER_CLI=gh\nISSUES=optional\n' > "$R/.claude/project.conf"
# Each script has a per-repo root guard of its own; resolve.sh's STOP there is tested in sweep/tests.sh.
# guards: unpark writes under the root's work/ (safety); read.sh reads the root's own work/
# (contract: load SKILL.md step 2)
check "per-repo root: unpark and read STOP in one line, exit 1" "STOP: cd into one of: RepoA RepoB rc=1|STOP: cd into one of: RepoA RepoB rc=1" \
    "$( (ld "$R" unpark SLUG=x; echo "rc=$?") | paste -sd' ')|$( (ld "$R" read; echo "rc=$?") | paste -sd' ')"
# guards: gh runs with an empty -R against the cwd repo (bit)
check "read: gh issue with repo=NONE makes no call" "== issue #4
(repo=NONE: no gh call; cd into a sub-repo with an origin)" "$(grep -A1 '^== issue' <<<"$(ld "$R/RepoB" read ISSUE=4)")"
}

# --- scratch.sh: a path is judged by where it really is, under a temp dir of the fixture's own
scratch_section() {
local SR="$TMP/sr" FT PAD MK top="$TMP"
FT="$SR/ft"; PAD="$FT/claude/s/1/scratchpad"; MK="$FT/tmp.Ab12Cd34Ef"
mkdir -p "$PAD/job/a/deep" "$PAD/keep" "$MK/t" "$FT/other/x" "$SR/bin"
printf x > "$PAD/job/a file"; printf x > "$PAD/keep/f"
# out leads from the scratchpad to the real temp dir, where the folder this run lives in is a place's root.
while [[ "${top##*/}" != tmp.* && "$top" == /*/* ]]; do top="${top%/*}"; done
link "$PAD/keep" "$PAD/lnk"; link "${top%/*}" "$PAD/out"
# The refusals run with an rm that only records its call: a helper that stops refusing deletes nothing here.
printf '#!/bin/sh\necho "$*" >> "%s/rm.log"\n' "$SR" > "$SR/bin/rm"; chmod +x "$SR/bin/rm"
sr() { (cd "$PAD" && TMPDIR="$FT" bash "$ROOT_DIR/skills/scratch.sh" rm "$@" 2>&1; echo "rc=$?"); }
dry() { (cd "$PAD" && TMPDIR="$FT" PATH="$SR/bin:$PATH" bash "$ROOT_DIR/skills/scratch.sh" rm "$@" 2>&1 | grep -c '^scratch: refused: '); }
nw() { TMPDIR="$FT" PATH="$SR/bin:$PATH" bash "$ROOT_DIR/skills/scratch.sh" new "$@" 2>&1; }
# guards: the helper deletes a place's root, the temp dir, a path outside it or in no throwaway place, under a $TMPDIR outside the system temp dir, through a link or a .. climb, or the good half of a list it refuses; the deletes that go show it does not refuse everything; new makes a folder in no throwaway place, under a name that climbs, nests or holds a colon, or hands back one that exists (safety)
check "scratch: new refuses an empty name, a slash, a colon, a .., an existing folder and a place that is no scratchpad, making none of them, and makes a fresh empty folder and prints it; rm: the scratchpad, the temp dir, a path outside temp or in no throwaway place, a $TMPDIR outside the system temp dir as a temp dir, a link, a path through a link out, a .. climb and a mixed list are refused and delete nothing; a folder and a file below the scratchpad and one in a mktemp folder go, a missing path is passed over" \
    "6|made|1 1 1 1 1 1 1 1|1|no rm|f|rc=0||" \
    "$({ for a in "" a/b a:b .. keep; do nw "$PAD" "$a"; done; nw "$FT/other" fresh; } | grep -c '^scratch: refused: ')|$(p="$(nw "$PAD" fresh)" && [[ "$p" -ef "$PAD/fresh" && -z "$(ls -A "$PAD/fresh")" && ! -e "$FT/other/fresh" && ! -e "$PAD/a:b" ]] && echo made)|$(for a in "$PAD" "$FT" /dev/null "$FT/other/x" lnk "out/${top##*/}" job/../../../.. "keep|$FT/other/x"; do IFS='|' read -r -a l <<<"$a"; dry "${l[@]}"; done | paste -sd' ')|$(cd "$PAD" && TMPDIR=/ PATH="$SR/bin:$PATH" bash "$ROOT_DIR/skills/scratch.sh" rm /usr 2>&1 | grep -c 'is under no temp dir$')|$([[ -e "$SR/rm.log" ]] && cat "$SR/rm.log" || echo 'no rm')|$(ls -A "$PAD/keep")|$(sr job/a "$PAD/job/a file" "$MK/t/" "$PAD/none")|$(ls -A "$PAD/job")|$(ls -A "$MK")"
}

# --- resolve.sh
# The first proj builds the fixture template, which the jobs would otherwise race to build.
proj "$TMP/solo" 'PEOPLE=solo' 'TRACKER_CLI=none'
proj "$TMP/shared" 'PEOPLE=shared'
par lite_section; par caps_section; par pull_section; par worktree_section; par envlib_section; par shared_section; par root_section; par scratch_section

# --- task.sh (load)
printf '# Plan: #3 Thing\n- [ ] a\n' > "$TMP/solo/.claude/work/current/plan.md"
mkdir -p "$TMP/solo/.claude/work/parked/alpha" "$TMP/solo/.claude/work/parked/beta" "$TMP/solo/.claude/work/parked/gamma"
printf '# Handoff\n\n**Blocked on:** PR #7\nmerged upstream. Resume with `/load alpha`.\n\n**Start here:** x\n' > "$TMP/solo/.claude/work/parked/alpha/handoff.md"
printf '# Plan: beta\n' > "$TMP/solo/.claude/work/parked/beta/plan.md"
printf '# Handoff\n\nBlocked on: issue #12\nclosed upstream. Resume with `/load gamma`.\n- a list item\n' > "$TMP/solo/.claude/work/parked/gamma/handoff.md"
# guards: the Blocked-on join breaks for the bold form, the plain form or a list-item end, or
# resolve stops passing task.sh's lines through (bit |
# contract: load SKILL.md step 1)
check "resolve: CURRENT, then each parked task with its wrapped blocker" "CURRENT: # Plan: #3 Thing
PARKED alpha: PR #7 merged upstream. Resume with \`/load alpha\`.
PARKED beta: (no blocker recorded)
PARKED gamma: issue #12 closed upstream. Resume with \`/load gamma\`." "$(task_lines "$(ld "$TMP/solo" resolve)")"
rm -r "$TMP/solo/.claude/work/parked/gamma"
rm "$TMP/solo/.claude/work/current/plan.md"; printf '# Handoff\n' > "$TMP/solo/.claude/work/current/handoff.md"
# guards: a plan-less current/ stops printing LEFTOVERS and /load reports no task (contract: load
# SKILL.md step 1)
check "task: LEFTOVERS" 1 "$(has '^LEFTOVERS: handoff.md $' "$(shared "$TMP/solo" task)")"
rm "$TMP/solo/.claude/work/current/handoff.md"

# --- unpark.sh
D="$TMP/solo/.claude"
printf '# Plan: beta\n' > "$D/work/decisions.md"; git -C "$D" add -A; git -C "$D" commit -q -m "park alpha and beta"
printf 'edited, not committed\n' >> "$D/work/decisions.md"
out="$(ld "$TMP/solo" unpark SLUG=alpha)"
# guards: the lifted blocker or the push line is lost from the report (bit |
# contract: load SKILL.md unpark step)
check "unpark: committed, no origin to push to, then the blocker it lifted" "UNPARKED, committed
not pushed: no origin
was blocked on: PR #7 merged upstream. Resume with \`/load alpha\`." "$out"
# guards: the stale Blocked on stays in the unparked handoff, or the move half-happens
# (bit)
check "unpark: handoff moved, its Blocked on paragraph removed, one blank line left" "# Handoff

**Start here:** x
moved" "$(cat "$D/work/current/handoff.md"; [[ -e "$D/work/parked/alpha" ]] || echo moved)"
# guards: the unpark commit sweeps in the user's uncommitted decisions.md edit (bit | safety)
check "unpark: only the moved paths committed, the unstamped handoff with them" "Unpark alpha| M work/decisions.md" "$(git -C "$D" log -1 --format=%s)|$(git -C "$D" status --short)"
rm "$D/work/current/handoff.md"; printf '# Plan: gamma\n' > "$D/work/current/plan.md"
# guards: the slug regex goes and git mv parked/../* moves all of work/ into current/ (safety)
check "unpark: not a slug, STOP" yes "$(starts "STOP: no parked task '..'" "$(ld "$TMP/solo" unpark SLUG=..)")"
mkdir -p "$D/work/parked/delta"
printf '# Handoff\r\n**Machine:** box - parked 2026-10-19 10:00 - abc1234\r\n**Blocked on:** PR #9\r\nmerged. Resume with `/load delta`.\r\n\r\n**Start here:** x\r\n' > "$D/work/parked/delta/handoff.md"
printf 'notes\n' > "$D/work/parked/delta/.notes"
git -C "$D" add work/parked/delta; git -C "$D" commit -q -m "park delta" -- work/parked/delta
printf '*.log\n' >> "$D/.git/info/exclude"; printf 'log\n' > "$D/work/parked/delta/run.log"
ino="$(ls -i "$D/work/parked/delta/handoff.md" | awk '{ print $1 }')"
# guards: the guard goes and the parked files overwrite the current task's (safety)
# guards: a leftover handoff.md with no plan, untracked, is overwritten by the parked one (bit | safety)
check "unpark: STOP while current holds a plan.md, or a leftover handoff.md alone; the task stays parked" "STOP: work/current holds a plan.md; /park that task first
rc=1
STOP: work/current holds handoff.md and no plan.md; list them and ask what to do with them, then unpark, or rerun with LEFTOVERS=park to move them to work/parked/leftovers-<date>
rc=1
parked" "$(ld "$TMP/solo" unpark SLUG=delta; echo "rc=$?"; mv "$D/work/current/plan.md" "$D/work/current/handoff.md"; ld "$TMP/solo" unpark SLUG=delta; echo "rc=$?"; [[ -f "$D/work/parked/delta/handoff.md" ]] && echo parked)"
# guards: read.sh stops unparking for SLUG, or keeps the CR on the lifted blocker
# (contract: load SKILL.md unpark step | platform: Write emits CRLF)
# guards: an unpark the user allowed past a leftover handoff.md has no way on, or loses the leftover (bit | safety)
out="$(ld "$TMP/solo" read SLUG=delta LEFTOVERS=park)"
check "read: SLUG unparks first, the lifted blocker from a CRLF handoff before the sections; LEFTOVERS=park parks the leftover into the commit" "yes
UNPARKED, committed
not pushed: no origin
was blocked on: PR #9 merged. Resume with \`/load delta\`.
== task (none)|work/parked/leftovers-D/handoff.md" \
    "$(starts 'leftovers parked: work/parked/leftovers-' "$out"; sed -n 2,5p <<<"$out")|$(git -C "$D" show --name-only --format= HEAD | grep leftovers | sed 's/leftovers-[0-9-]*/leftovers-D/')"
git -C "$D" rm -rq -- 'work/parked/leftovers-*'; git -C "$D" commit -q -m drop -- work/parked
# guards: the unstamp rewrites a CRLF handoff as LF, or a dotfile stays and rmdir fails mid-unpark,
# or a file the docs repo ignores, which git mv refuses, fails every unpark of its task, or the
# unstamp moves a temp file over the handoff, which takes that file's owner-only mode and turns a
# symlinked handoff into a copy (platform: sed -i LF rewrite | bit)
check "unpark: stamp taken off, CRLF kept, dotfiles moved" "$(printf '# Handoff\r\n**Machine:** box - saved 2026-10-19 10:00 - abc1234\r\n\r\n**Start here:** x\r\n')|moved|$ino" "$(cat "$D/work/current/handoff.md")|$([[ -f "$D/work/current/.notes" && -f "$D/work/current/run.log" && ! -e "$D/work/parked/delta" ]] && echo moved)|$(ls -i "$D/work/current/handoff.md" | awk '{ print $1 }')"
# guards: read.sh carries on reading after an unpark STOP (contract: load SKILL.md unpark step)
check "read: a failed unpark reads nothing" "STOP: no parked task 'nope'; parked: beta
rc=1" "$(ld "$TMP/solo" read SLUG=nope; echo "rc=$?")"
rm -f "$D/work/current/handoff.md" "$D/work/current/.notes" "$D/work/current/run.log"

# --- read.sh (through load/read.sh)
printf '# Plan: #3 Thing\n## Tasks\n- [x] done\n      Verify by: x\n- ~~struck~~\n1. [x] numbered\n- [ ] a\n      Verify by: y\n## Open questions\n- [x] kept\n' > "$D/work/current/plan.md"
mkdir -p "$D/work/issues"; printf '# #3 Thing\nStatus: open | Created: 2026-10-22\n' > "$D/work/issues/3-thing.md"
printf '# Traps\n\n### <template>\n\n### One\n\n### Two\n' > "$D/work/traps.md"
out="$(ld "$TMP/solo" read SLUG= CLAUDE_CONFIG_DIR="$C")"
# guards: a section disappears, moves, or appears where it should not (a machine section in a
# single-machine project), or the project or global trap counts break, as when traps.sh's global
# count takes the template or its Applies filter lets another OS's trap in (bit |
# contract: load SKILL.md report)
check "read: section headers in order, trap counts and titles" "== task # Plan: #3 Thing
== work/current/handoff.md
== work/current/plan.md
== issue #3
== work/traps.md
project traps: 2
### One
### Two
== global traps
global: 3 entries; applying on $(os_name):
### Everywhere
### Here
applying: 2
== open issues
== TEMPORARY markers
== docs repo status
== $TT/solo (main)
== work/decisions.md (last 40 lines)
== work/traps.md (last 40 lines)
### One
### Two" "$(grep -E '^(== |project traps:|global:|### (One|Two|Everywhere|Here|Elsewhere)$|applying:)' <<<"$out")"
# guards: the cap drops an open item, an open question or a heading, keeps a done item of a
# numbered list, or the full: file loses the done items it cut (contract: load/SKILL.md step 2 full: line)
check "read: plan capped to open items, the full: file whole" "# Plan: #3 Thing
## Tasks
- [ ] a
      Verify by: y
## Open questions
- [x] kept
(3 done or struck items not shown: they are in the full: file)
1" "$(sed -n '/^== work\/current\/plan.md$/,/^== issue/p' <<<"$out" | sed '1d;$d'; has '^      Verify by: x$' "$(cat "$(sed -n 's/^full: //p' <<<"$out")")")"
rm -r "$D/work/issues" "$D/work/traps.md"

# --- machine.sh, and read.sh's machine section
# A fake hostname with a dotted full name, since Git Bash's own has no short form to differ from.
mkdir -p "$TMP/hbin"; printf '#!/bin/sh\n[ "$1" = -s ] && echo here || echo here.example.com\n' > "$TMP/hbin/hostname"; chmod +x "$TMP/hbin/hostname"
PATH="$TMP/hbin:$PATH"; H=here
sha="$(git -C "$TMP/solo" rev-parse --short HEAD)"
printf '# Handoff\n\n**Machine:** box - saved 2026-10-19 10:00 - %s\n' "$sha" > "$D/work/current/handoff.md"
mout="$(ld "$TMP/solo" machine)"
git init -q --bare "$TMP/solo-code.git"; git -C "$TMP/solo" push -q "$TMP/solo-code.git" HEAD:main
git clone -q "$TMP/solo-code.git" "$TMP/solo-other"; git -C "$TMP/solo-other" commit -q --allow-empty -m "other machine"; git -C "$TMP/solo-other" push -q origin main
osha="$(git -C "$TMP/solo-other" rev-parse --short HEAD)"; git -C "$TMP/solo" remote add origin "$TMP/solo-code.git"
printf '# Handoff\n\n**Machine:** box - saved 2026-10-19 10:00 - %s\n' "$osha" > "$D/work/current/handoff.md"
behind="$(ld "$TMP/solo" machine | sed -n 2p)"; git -C "$TMP/solo" remote remove origin
# guards: the code-repo history lookup breaks (contract: load SKILL.md step 2); or a commit pushed from
# another machine and not yet fetched reads as DIVERGED, a STOP that a fetch would clear (contract: load SKILL.md step 2 BEHIND)
# guards: this machine is named in full where its own stamp carries the short name, and /load reports the save as another machine's (contract: load SKILL.md step 2 names a different machine)
check "machine: SHA in the code repo's history; one only on origin is BEHIND after a fetch" "**Machine:** box - saved 2026-10-19 10:00 - $sha  (this machine: $H)
SHA $sha in history (code repo)|BEHIND: $osha is on origin but not in this checkout (code repo, fetched now): pull it before working" "$mout|$behind"
dsha="$(git -C "$D" rev-parse --short HEAD)"
printf '# Handoff\r\n\r\n**Machine:** box - saved 2026-10-19 10:00 - %s\r\n' "$dsha" > "$D/work/current/handoff.md"
# guards: the docs-repo fallback or its CR strip goes, so the same host's save reads as DIVERGED
# (bit | platform: CRLF handoff)
check "machine: SHA in the docs repo's history" "**Machine:** box - saved 2026-10-19 10:00 - $dsha  (this machine: $H)
SHA $dsha in history (docs repo)" "$(ld "$TMP/solo" machine)"
printf '# Handoff\n\n**Machine:** box - saved 2026-10-19 10:00 - 0123abc\n' > "$D/work/current/handoff.md"
printf 'PEOPLE=solo\nTRACKER_CLI=none\nMACHINES=multi\n' > "$D/project.conf"; env_forget
out="$(ld "$TMP/solo" read; echo "rc=$?")"
# guards: the DIVERGED STOP goes and a session merges or resets over another machine's work, or
# sections follow it (bit | safety)
check "read: DIVERGED ends the call with a STOP naming both stamps" "**Machine:** box - saved 2026-10-19 10:00 - 0123abc  (this machine: $H)
DIVERGED: 0123abc not in this repo's history nor the docs repo's
STOP: DIVERGED: the handoff's stamp is 'box - saved 2026-10-19 10:00 - 0123abc'; this machine is '$H - $sha'. Report both and end the turn; never merge, reset or reconcile.
rc=1" "$(sed -n '/^== machine$/,$p' <<<"$out" | tail -n +2)"
printf 'PEOPLE=solo\nTRACKER_CLI=none\n' > "$D/project.conf"; env_forget

par_collect lite_section caps_section pull_section worktree_section envlib_section shared_section root_section scratch_section
summary
