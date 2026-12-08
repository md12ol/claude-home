#!/usr/bin/env bash
# Tests for check/run.sh: one evidence line per command, SKIP for what may not run; and for
# test-lib.sh's isolation. Run through skills/test.sh.
# shellcheck disable=SC2154  # _fix is set by test-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
# The worktree's own hooks, not the installed ones, so the suite tests the env.sh beside it.
export CLAUDE_CONFIG_DIR="$ROOT_DIR"
# A /check run with FRESH=1 runs this suite too; inherited, it would defeat the reuse checks below.
unset FRESH
run() { bash "$ROOT_DIR/skills/check/run.sh" "$@" 2>&1; }
# The status and label of each evidence line in $out, then its summary without the logs path.
st() { grep -E '^(PASS|FAIL|SKIP|HITS) +[a-z-]+' <<<"$out" | awk '{print $1, $2}' | paste -sd'|'; }
sum() { sed -n 's/^== summary: \(.*\) - logs in .*/\1/p' <<<"$out"; }
conf() { printf '%s\n' "$@" > "$P/.claude/project.conf"; }

# --- a SUB_REPOS root: --repo picks one sub-repo
repo_section() {
B="$TMP/multi"; mkdir -p "$B/.claude" && repo "$B/A" && repo "$B/B"
printf 'SUB_REPOS="A B gone"\nTEST_CMD="pwd"\n' > "$B/.claude/project.conf"
out="$(cd "$B" && run --repo B --no-audit)"
gone="$(cd "$B" && run --repo gone --no-audit | sed 's/ - logs in .*//')"
nosuch="$(cd "$B" && run --repo nosuch --no-audit; echo "exit $?")"
# guards: --repo ignored, so /check reports every sub-repo, or the wrong one, as the one asked for
# (contract: check/SKILL.md step 1 passes --repo <name> to run.sh)
# guards: a listed repo with no checkout runs something, or the summary is not its last line (bit | contract: check/SKILL.md step 1 reads the == summary line last); a mistyped --repo ends as a SKIP and exit 0
check "repo: --repo at a SUB_REPOS root checks that repo alone, in its dir; a missing one is SKIP, summary last; an unlisted one is a usage error" \
    "== B  ($TT/multi/B)|== checked commit: <id> (main)|1|1 pass, 0 fail, 3 skip, 0 hits|== gone  ($TT/multi/gone)|1|== summary: 0 pass, 0 fail, 1 skip, 0 hits|usage: --repo nosuch is not in SUB_REPOS (A B gone)|exit 2" \
    "$(grep '^== [^s]' <<<"$out" | sed -E 's/: [0-9a-f]{7,} /: <id> /' | paste -sd'|')|$(has '^PASS +test +exit 0 - .*/multi/B$' "$out")|$(sum)|$(sed -n 1p <<<"$gone")|$(has '^SKIP +gone +no checkout at .*/multi/gone$' "$gone")|$(tail -n +2 <<<"$gone" | grep -v '^SKIP ' | paste -sd'|')|$(paste -sd'|' <<<"$nosuch")"
}

# --- reuse: a passing result on an unchanged clean tree is printed again instead of rerun
reuse_section() {
R="$TMP/reuse"; proj "$R" "TEST_CMD='test ! -f $TMP/failflag && echo ok'"
echo '.claude/' >> "$R/.git/info/exclude"
cd "$R" || return
reused='^== reused from [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}: same clean tree, commands and tools; FRESH=1 reruns - logs in '
out="$(run --no-audit)"
out="$(run --no-audit)"; rc=$?
# guards: the reuse summary changes shape, the store lands in the work tree, the evidence is not
# reprinted (contract: done/gate-scan.sh parses " - reused from "), or the summary names an empty log dir
check "reuse: an unchanged tree is reused, its evidence and summary printed, the stored logs named, the tree clean" \
    "1|1|1|1|rc=0|" \
    "$(has "$reused" "$out")|$(has '^PASS +test +exit 0 - [0-9]+s - `test ! -f .* && echo ok` - ok$' "$out")|$(has '^== summary: 1 pass, 0 fail, 3 skip, 0 hits - reused from [0-9-]{10} [0-9:]{5} - logs in ' "$out")|$(find "$(sed -n 's/^== summary: .* - logs in //p' <<<"$out")" -name '*test*' | grep -c .)|rc=$rc|$(git -C "$R" status --porcelain)"
git -C "$R" worktree add -q -b side "$TMP/rwt" 2>/dev/null && echo s > "$TMP/rwt/s.txt" && git -C "$TMP/rwt" add s.txt && git -C "$TMP/rwt" commit -q -m side
wt="$(run --dir "$TMP/rwt" --no-audit)"
# guards: /done's /check runs on the main checkout instead of the task branch's worktree, or a reused result names no commit, so recheck.sh's SINCE is a commit never checked (bit | contract: done/SKILL.md takes the checked commit as recheck.sh's SINCE)
check "checked commit: the reused run names HEAD; --dir checks the worktree and names its commit" \
    "== checked commit: $(git -C "$R" rev-parse --short HEAD) (main)|== rwt  ($TT/rwt)|== checked commit: $(git -C "$TMP/rwt" rev-parse --short HEAD) (side)|1" \
    "$(grep '^== checked commit' <<<"$out")|$(grep '^== [^cs]' <<<"$wt")|$(grep '^== checked commit' <<<"$wt")|$(has '^PASS +test ' "$wt")"
git -C "$R" worktree remove --force "$TMP/rwt"
sed -i "2s/^time [0-9]*/time $(($(date +%s) - 90000))/" "$R/.git/claude-check.last"
stale="$(has "$reused" "$(run --no-audit)")"
echo x > "$R/a.txt"
# guards: a stored PASS reported for a dirty tree, which feeds the /done merge gate (safety)
# guards: a stored PASS reused past its 24 hours, after the tools may have changed (safety)
check "reuse: a store over 24 hours old reruns; an untracked file reruns" "0|0" "$stale|$(has "$reused" "$(run --no-audit)")"
git -C "$R" add a.txt && git -C "$R" commit -q -m a
# guards: a stored PASS reported for a new HEAD tree (safety)
check "reuse: a committed change reruns" 0 "$(has "$reused" "$(run --no-audit)")"
touch "$TMP/failflag"
out="$(FRESH=1 run --no-audit)"
out="$out"$'\n'"$(run --no-audit)"
# guards: a FAIL hidden behind the older stored PASS of the same tree (safety)
check "reuse: a failure is never reused and is run again" "0|2" "$(has "$reused" "$out")|$(has '^FAIL +test ' "$out")"
rm "$TMP/failflag"
}

P="$TMP/proj"; proj "$P" 'TEST_CMD="echo ok"' 'FMT_CMD="cargo fmt"'
par repo_section; par reuse_section
cd "$P" || exit 1
printf '# Plan: X\r\n\r\n- [x] Tick a `[~]` item\r\n      Verify by: `true`\r\n- [~] Fix the parser (unverified since 2026-10-01)\r\n      Verify by: `bash test.sh` passes\r\n- [ ] Open\r\n2. [~] Look at it\r\n\r\n## Open questions\r\n' > "$P/.claude/work/current/plan.md"
out="$(run --no-audit)"; rc=$?
# guards: a [~] item or its Verify by: missed or garbled, or a ticked item that names the marker in its text listed as one, so the report pairs evidence with the wrong item; the plan lines land after the summary (contract: check/SKILL.md section 2, Plan items)
check "plan: one line per [~] item with its Verify by, CRLF and numbered items included, before the summary" \
    'plan: Fix the parser | `bash test.sh` passes|plan: Look at it | (no Verify by)|== summary' \
    "$(grep -A1 -E '^plan: ' <<<"$out" | sed 's/ - logs in .*//; s/: [0-9].*//' | paste -sd'|')"
rm "$P/.claude/work/current/plan.md"
logs="$(sed -n 's/^== summary: .* - logs in //p' <<<"$out")"
# guards: the summary counts or the exit code drift from the evidence lines (contract: done/gate-scan.sh reads the counts, and orchestrate/merge.sh, where it exists, exits with rc), or a rewriting formatter runs instead of SKIP fmt (safety);
# or each test run leaves its log folders in the user's temp folder (platform: Git Bash /tmp is the user's temp folder, which nothing empties)
check "run: statuses, summary and exit code; the logs inside the test's scratch dir" "PASS test|SKIP build|SKIP lint|SKIP fmt|1 pass, 0 fail, 3 skip, 0 hits|rc=0|1" \
    "$(st)|$(sum)|rc=$rc|$([[ "${logs%/*}" -ef "$_fix/tmp" ]] && echo 1)"
# guards: a non-ASCII separator in the output, which a cp1252 console mangles (platform: a cp1252 console)
check "run: output is ASCII" 0 "$(ascii "$out")"

mkdir -p "$P/.claude/local"
printf '# Checks\n\n```check\n# a comment\nstyle: echo fine\ndata: exit 77\nboom: echo "assertion failed: x"; exit 3\ntool: nonexistent-tool-xyz --version\n[other]\nnever: echo no\n```\n' > "$P/.claude/local/check.md"
out="$(run --no-audit)"; rc=$?
# guards: the addendum is not shown to the session before the evidence (bit)
check "local: local/check.md is printed first, whole, and its end marked" "--- local/check.md (wins over this file) ---|# Checks|1" \
    "$(head -n2 <<<"$out" | paste -sd'|')|$(has '^--- end of local/check.md$' "$out")"
# guards: exit 77 or a local 127 counted as a failure, a FAIL lost, or another repo's [other] section run (bit; contract: gate-scan.sh counts)
check "local: label lines map 0, 77, 3 and 127, the [other] section is skipped" \
    "PASS test|SKIP build|SKIP lint|SKIP fmt|PASS style|SKIP data|FAIL boom|SKIP tool|2 pass, 1 fail, 5 skip, 0 hits|rc=1" "$(st)|$(sum)|rc=$rc"
rm -r "$P/.claude/local"

# The project's own commands see the caller's environment, not env.sh's keys.
conf "TEST_CMD='echo \"work=\${WORK_CURRENT-unset} host=\${HOST-unset} env=\${env_path-unset} os=\${OS-unset}\"'"
out="$(env -u WORK_CURRENT -u HOST -u env_path OS=caller-os bash "$ROOT_DIR/skills/check/run.sh" --no-audit 2>&1)"
# guards: env.sh keys leak into the project's commands (bit)
check "env: TEST_CMD sees no env.sh key and the caller's OS" 1 \
    "$(has '^PASS +test +exit 0 - [0-9]+s - .* - work=unset host=unset env=unset os=caller-os$' "$out")"

# A project's skills/check/local.sh takes over before any command, once, with the flags passed on.
mkdir -p "$P/.claude/skills/check" "$P/.claude/local"
printf '# Shared-like\nRun local.sh.\n' > "$P/.claude/local/check.md"
printf '#!/usr/bin/env bash\necho "local.sh ran with: $* CHECK_LOCAL=${CHECK_LOCAL:-}"\nexec bash "%s/skills/check/run.sh" "$@"\n' "$ROOT_DIR" > "$P/.claude/skills/check/local.sh"
out="$(run --no-audit)"
# guards: local.sh loses the flags or CHECK_LOCAL, so a project's copy of run.sh recurses or runs twice (contract: a project's .claude/skills/check/local.sh)
check "local.sh: runs with the flags and CHECK_LOCAL=1, checks and addendum once" "1|1|1" \
    "$(has '^local.sh ran with: --no-audit CHECK_LOCAL=1$' "$out")|$(has '^PASS +test ' "$out")|$(has '^--- local/check.md' "$out")"
rm -r "$P/.claude/skills" "$P/.claude/local"

# A project audit that reads .rs only: the files it does not read are named, never clean.
mkdir -p "$P/.claude/checks"
printf '#!/usr/bin/env bash\nfile="${1:?usage: comment_audit.sh <file.rs>}"\necho "  clean: $file"\n' > "$P/.claude/checks/comment_audit.sh"
printf 'fn main() {}\n' > "$P/lib.rs"; printf '# TODO: later\nx = 1\n' > "$P/x.py"; printf '#!/usr/bin/env bash\necho hi\n' > "$P/new.sh"
printf '#!/usr/bin/env bash\ncheck "x" 1 1\n' > "$P/x_test.sh"
out="$(run)"
# guards: a .py or .sh reported clean by an .rs-only audit, or its path printed as /tmp (bit; platform: Git Bash /tmp);
# or a changed test file never reaches the test-style audit, or its hits count as a failure (contract: check/SKILL.md, HITS are advisory)
check "audit: only the covered file counts as clean, the others are named; the changed test file's hits are HITS" \
    "1|1|1|1|0" \
    "$(has '^PASS +comment-audit +1 changed files clean \(comment_audit.sh\) - 3 not covered \(comment_audit.sh reads \.rs only\)$' "$out")|$(has "^      \\| not covered: x.py \\($TT/proj/.claude/checks/comment_audit.sh reads \\.rs only\\)\$" "$out")|$(has "^      \\| not covered: new.sh \\($TT/proj/.claude/checks/comment_audit.sh reads \\.rs only\\)\$" "$out")|$(has '^HITS +test-audit +1 in 1 changed test files \(test-style\)' "$out")|$(has '^FAIL' "$out")"
rm -r "$P/.claude/checks" "$P/lib.rs" "$P/x.py" "$P/new.sh" "$P/x_test.sh"

conf 'TEST_CMD="bash skills/test.sh"' 'LINT_CMD="nonexistent-tool-xyz --version"' 'FMT_CMD="black -l 100 ."'
out="$(run --no-audit)"; rc=$?
# guards: a project.conf command that cannot start (exit 127) reported as SKIP, so the gate passes (bit);
# or black's -l (line length) read as a list-only flag, so /check rewrites the tree (safety)
check "conf: a missing script or tool (exit 127) is FAIL; black -l is not run" "2|1|FAIL test|SKIP build|FAIL lint|SKIP fmt|0 pass, 2 fail, 2 skip, 0 hits|rc=1" \
    "$(has '^FAIL +(test|lint) +exit 127 - ' "$out")|$(has '^SKIP +fmt +`black -l 100 .` would rewrite files' "$out")|$(st)|$(sum)|rc=$rc"

# test-lib.sh's own isolation, read in a test file run alone with its scratch dir below a repo.
repo "$TMP/above" && mkdir -p "$TMP/above/t"
# guards: a fixture that is no repo resolves to a repo above the scratch dir, which the scripts under test then commit to or fetch (safety; a run of its own: no other case has a repo above its scratch dir);
# or a test file run alone leaves its scratch dir in the user's temp folder (platform: Git Bash /tmp is the user's temp folder, which nothing empties)
check "test-lib: a file run alone finds no repo above its scratch dir, and removes that dir on exit" "ran:|" \
    "$(env -u TEST_TMP -u TEST_FIXTURES TMPDIR="$TMP/above/t" bash -c '. "$1"; echo "ran:$(git -C "$TMP" rev-parse --is-inside-work-tree 2>/dev/null)"' _ "$ROOT_DIR/skills/test-lib.sh")|$(ls -A "$TMP/above/t")"

par_collect repo_section reuse_section
summary
