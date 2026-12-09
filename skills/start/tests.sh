#!/usr/bin/env bash
# shellcheck disable=SC2154 # out and rc are set by capture in test-lib.sh
# Tests for the /start scripts (resolve, issue_number, the setup_ scripts) and what start alone reads from the shared
# task.sh and read.sh. sweep/tests.sh covers resolve.sh's shapes, load/tests.sh the rest of task.sh and read.sh.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
# A fake HOME laid out as an install: its .claude/hooks links into a config repo fixture holding the
# hooks under test, so the scripts resolve through them, CLAUDE_REPO names the fixture and the real
# ~/.claude is never consulted. A project that keeps its own copy of the skills and runs these
# tests there has no project.conf.example, so there the fixture gets the keys the set-up cases read.
CR="$TMP/cfg"; mkdir -p "$CR/hooks"; cp "$S"/*.sh "$CR/hooks/"; : > "$CR/install.sh"
if [[ -f "$ROOT_DIR/project.conf.example" ]]; then cp "$ROOT_DIR/project.conf.example" "$CR/"
else printf 'PEOPLE=solo  # solo | shared\nISSUES=required  # required | optional\nTRACKER_CLI=none  # none | gh\nTEST_CMD=""  # explicit commands or empty\n' > "$CR/project.conf.example"; fi
FH="$TMP/home"; mkdir -p "$FH/.claude"; link "$CR/hooks" "$FH/.claude/hooks"
sc() { cd "$1" && capture start "$2" HOME="$FH" CLAUDE_CONFIG_DIR=; }
# shared <dir> <script> <arg> [env...]: a shared script with the skill argument start/SKILL.md passes.
shared() { local d="$1" sc="$2" a="$3"; shift 3; (cd "$d" && env HOME="$FH" CLAUDE_CONFIG_DIR= "$@" bash "$ROOT_DIR/skills/$sc.sh" "$a" 2>&1); }
task_lines() { sed -n '/^== task$/,$p' <<<"$1" | tail -n +2; }

# --- resolve.sh: task.sh's start mode under == task
proj "$TMP/solo" 'PEOPLE=solo' 'TRACKER_CLI=none'
sc "$TMP/solo" resolve
# guards: start mode drops NO SPEC, so a task is planned in a project with no spec (contract: start/SKILL.md step 1 stops on NO SPEC)
check "resolve: NO SPEC under == task" "NO SPEC" "$(task_lines "$out")"
proj "$TMP/ghp" 'TRACKER_CLI=gh' 'TRACKER_REPO=acme/x' 'ISSUES=optional'
: > "$TMP/solo/.claude/spec.md"; printf '# Plan: #3 Thing\n- [ ] a\n' > "$TMP/solo/.claude/work/current/plan.md"
mkdir -p "$TMP/solo/.claude/local"; printf '1. An item.\n' > "$TMP/solo/.claude/local/start.md"
sc "$TMP/solo" resolve
# guards: start mode's label for the live task changes, or a long addendum before it hides it, so
# /start plans over an unfinished task (contract: start/SKILL.md step 1)
check "resolve: UNFINISHED for the live plan, before the addendum" "UNFINISHED: # Plan: #3 Thing
--- local/start.md (wins over this file) ---
1. An item." "$(task_lines "$out")"
rm -r "$TMP/solo/.claude/local"

# --- issue_number.sh
I="$TMP/solo/.claude/work/issues"
sc "$TMP/solo" issue_number
# guards: an ls error for a missing issues dir leaks into the number the new issue takes one more than (contract: start/SKILL.md step 1 numbers a new issue one past what it prints)
check "issue_number: nothing with no issues dir" "" "$out"
mkdir -p "$I"; : > "$I/2-two.md"; printf '# #10 Ten\nStatus: open | Created: 2026-10-22\n' > "$I/10-ten.md"; : > "$I/README.md"
sc "$TMP/solo" issue_number
# guards: a lexical sort picks 2 over 10 and the new issue reuses a number (contract: start/SKILL.md step 1 numbers a new issue one past what it prints)
check "issue_number: highest, numerically" "10" "$out"

# --- read.sh: blocked-by and decision-needed, the lines /start stops on
printf '# #11 Eleven\r\nStatus: open | Created: 2026-10-22\r\n\r\nDepends on #10 and #2. Blocked by #99.\r\nSolution: Keep the flag.\r\n' > "$I/11-eleven.md"
# guards: the open-issue filter or the text form breaks, so /start plans a blocked issue, or a known Solution reads as decision-needed (bit; contract: start/SKILL.md step 2 stops on a blocked-by: #<m> line)
# guards: a \r survives into the lines read from a CRLF issue file (platform: a CRLF file read as
# text; Git Bash's sed drops the \r, so only Linux and macOS see it)
check "read: blocked-by for open and missing blockers only, no decision-needed for a known Solution, a CRLF file read as text" "== issue #11
# #11 Eleven
Status: open | Created: 2026-10-22

Depends on #10 and #2. Blocked by #99.
Solution: Keep the flag.
blocked-by: #10
blocked-by: #99 (no issue file)" "$(sed -n '/^== issue/,/^== work\/traps.md$/p' <<<"$(shared "$TMP/solo" read start ISSUE=11)" | sed '$d')"
mkdir -p "$TMP/bin"
cat > "$TMP/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
    "issue view 5 -R acme/x --json number,title,state,labels,body -q "*) printf 'title:\tadd export\nstate:\tOPEN\nlabels:\t\nnumber:\t5\n--\nBody text.\nSolution: Unknown: needs the owner call\n' ;;
    "issue view 6 "*) echo "fake gh: no issue 6" >&2; exit 1 ;;
    "issue view 5 -R acme/x --json body,blockedBy -q "*) printf 'native:https://github.com/acme/x/issues/13 https://github.com/other/y/issues/7\nBody text.\n' ;;
    "issue list -R acme/x --state open --limit 30") printf '5\tadd export\n' ;;
    *) echo "fake gh: unexpected: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$TMP/bin/gh"
gfail="$(shared "$TMP/ghp" read start ISSUE=6 PATH="$TMP/bin:$PATH"; echo "rc=$?")"
# guards: the blockedBy URL mapping breaks, so a blocker in the own repo or another repo is misnamed (contract: start/SKILL.md step 2 names the blocker from the blocked-by: line);
# or a failed gh issue view reads as blocked-by: none and /start plans an issue it never read (safety);
# or the view drops its named fields, and an older gh fails every read on GitHub's classic-projects refusal (platform: an older gh);
# or step 4 has no branch pattern to name the branch by (contract: start/SKILL.md step 4);
# or the plain, unbolded Solution: form is missed, so /start plans past an open decision (contract: start/SKILL.md step 2 stops on a decision-needed: line)
check "read gh: native blocked-by, the repo's own as #<m>, another's in full; decision-needed from a plain Solution; a failed read stops; the branch pattern" "blocked-by: #13
blocked-by: other/y#7
decision-needed: the owner call|STOP: gh issue view 6 -R acme/x failed: fake gh: no issue 6. Report it and end the turn; no plan without the issue|rc=1|0|branch pattern: <n>-<slug>" \
    "$(grep -E '^(blocked-by|decision-needed): ' <<<"$(shared "$TMP/ghp" read start ISSUE=5 PATH="$TMP/bin:$PATH")")|$(tail -n2 <<<"$gfail" | paste -sd'|')|$(has '^blocked-by:' "$gfail")|$(grep '^branch pattern:' <<<"$gfail")"
printf '# #13 Thirteen\nStatus: open | Created: 2026-10-22\n\n**Solution:** Unknown: needs a decision on the cache format **\n\nDone when: x\n' > "$I/13-thirteen.md"
# guards: the bold Solution regex or the line order breaks, so /start plans past an open decision (bit; contract: start/SKILL.md step 2 stops on a decision-needed: line)
check "read: decision-needed after blocked-by" "blocked-by: none
decision-needed: a decision on the cache format" "$(sed -n '/^blocked-by: /,/^== work\/traps.md$/p' <<<"$(shared "$TMP/solo" read start ISSUE=13)" | sed '$d')"

# --- the set-up (setup.md): setup_inspect.sh (read-only), setup_conf.sh, setup_commit.sh
su() { local d="$1" sc="$2"; shift 2; (cd "$d" && run_skill_env start "setup_$sc" HOME="$FH" CLAUDE_CONFIG_DIR= -- "$@"); }
nosha() { sed -E 's/ [0-9a-f]{7,} / <sha> /' <<<"$1" | paste -sd'|'; }
KIN="$TMP/kin"; mkdir -p "$KIN/.claude" "$TMP/meadow"; echo '# rules' > "$KIN/.claude/rules.md"; echo 'PEOPLE=solo' > "$KIN/.claude/project.conf"
mkdir -p "$TMP/loft/.claude" "$FH/Projects"; : > "$TMP/loft/.claude/settings.local.json"
# guards: the family test goes, so a project under a family root misses its @rules.md, or an
# ordinary folder reads as one by its place or by any .claude/ in it, and the set-up stops or
# imports a missing file; or a bare name is read from anywhere but the cwd, such as the home folder's Projects (contract: start/setup.md step 1 reads target= and family=);
# or the example comes from the folder the skill sits in rather than the installed config repo, so
# a project's own copy of the skills, which holds none, stops every set-up (contract: setup_conf.sh
# reads the same example; a project's copy runs these scripts)
check "inspect: under a family root joins it, the example from the installed config repo; under an ordinary folder, or one with a bare .claude/, a plain project, no STOP" "family=yes (under $TT/kin; rules.md: yes)|example=$TT/cfg/project.conf.example|family=no|target=$TT/loft/demo exists=no|family=no" \
    "$(su "$TMP" inspect "$KIN/demo" | grep -E '^(STOP|family|example)' | paste -sd'|')|$(su "$TMP" inspect "$TMP/meadow/demo" | grep -E '^(STOP|family)')|$(su "$TMP/loft" inspect demo | grep -E '^(STOP|target|family)' | paste -sd'|')"
mkdir -p "$TMP/else/app/.claude/x" "$TMP/else/app/sub"; repo "$TMP/else/app" >/dev/null; : > "$TMP/else/app/Cargo.toml"
mkdir -p "$TMP/mono/ws/src/pkg/.claude" "$TMP/mono/ws/build" "$TMP/wthold/.worktrees/a"; : > "$TMP/mono/ws/src/pkg/.claude/project.conf"
link "$TMP/wthold/.worktrees/a" "$TMP/wtlink"
git -C "$TMP/else/app" worktree add -q -b wt-x "$TMP/app-wt" 2>/dev/null
printf '%s\n' "$TMP/wthold/.worktrees" > "$FH/.claude/worktrees-root"
# git names the main checkout by its physical path, /c/... on Git Bash, which tool_path keeps.
_drive_posix "$(git -C "$TMP/app-wt" rev-parse --path-format=absolute --git-common-dir)"; WT_MAIN="$(_parent "$_P")"
[[ "$WT_MAIN" =~ ^/[A-Za-z]/ ]] || WT_MAIN="$(tp "$WT_MAIN")"
ABOVE=".claude/ here would sit above it and serve every folder below that has none; set up inside it"
WTR="this machine's worktree root $TT/wthold/.worktrees"
# guards: a project set up in the home folder, inside a .claude/, at a family root (ending the
# family), in or around the worktree root (in any letter case on Windows), in a linked worktree no
# hook reads, above a project of its own as a workspace that keeps its packages under
# ws/src/<pkg>, or a second .claude/ inside a folder a project above already serves (safety); or a
# sibling of the worktree root named as ./../x/ from inside it is refused, its unresolved path
# walking up through the root, or a missing target's trailing slash drops its name, so the cwd
# stands in for it (bit | contract: start/setup.md step 1 stops on STOP: and reads target=; two
# runs of their own, as only a cwd in the root, or one a missing name is typed from, reaches
# them). The worktree root itself and a folder in it go through setup_refusal directly, with no
# script run of their own; so do a link to a folder in the root and a new folder below that link,
# whose path names no folder of the root (safety); the new folder by its status alone, as Git Bash's
# cygpath prints a missing path with the link resolved.
check "inspect: home, inside a .claude/, a family root, a worktree root, a linked worktree, above a project four folders down, a served folder: STOP first; ./../x/ from the root: none; a missing x/ is x; a link into the root and a new folder below it" "STOP: $TT/home is the home folder or a filesystem root, never one project's folder|STOP: $TT/kin/.claude/x is inside a .claude/: name the folder that holds it|STOP: $TT/kin is a family root (.claude/project.conf, no work/): set up a project in a folder below it|STOP: $TT/wthold holds nothing but $WTR: name a project's folder|STOP: $TT/app-wt is a linked worktree, which no hook reads a .claude/ from: set up its main checkout $WT_MAIN|STOP: $TT/mono/ws holds a project with a .claude/ of its own (src/pkg): a $ABOVE|STOP: $TT/mono holds a project with a .claude/ of its own (ws/src/pkg): a $ABOVE|STOP: $TT/solo/.claude already serves $TT/solo/inner: a second .claude/ inside it would split that project; add the folder to it (SUB_REPOS) or name a folder outside it|target=$TT/wthold/newproj exists=no|target=$TT/meadow/newp exists=no|$TT/wthold/.worktrees is, or is in, $WTR|$TT/wthold/.worktrees/x is, or is in, $WTR$(! is_windows || echo "|$TT/wthold/.WORKTREES/x is, or is in, $WTR")|$TT/wtlink is, or is in, $WTR|refused" \
    "$(for d in "$FH" "$KIN/.claude/x" "$KIN" "$TMP/wthold" "$TMP/app-wt" "$TMP/mono/ws" "$TMP/mono" "$TMP/solo/inner"; do su "$TMP" inspect "$d" | head -1; done | paste -sd'|')|$(su "$TMP/wthold/.worktrees" inspect ./../newproj/ | grep -E '^(STOP|target)' | paste -sd'|')|$(su "$TMP/meadow" inspect newp/ | grep -E '^(STOP|target)')|$(HOME="$FH" CLAUDE_CONFIG_DIR=; env_locate=1 . "$ROOT_DIR/skills/env-lib.sh"; . "$ROOT_DIR/skills/setup_refuse.sh"; { setup_refusal "$TMP/wthold/.worktrees"; setup_refusal "$TMP/wthold/.worktrees/x"; ! is_windows || setup_refusal "$TMP/wthold/.WORKTREES/x"; setup_refusal "$TMP/wtlink"; setup_refusal "$TMP/wtlink/new" >/dev/null && echo refused; } | paste -sd'|')"
rm "$FH/.claude/worktrees-root"; git -C "$TMP/else/app" worktree remove --force "$TMP/app-wt"
# guards: inspect's detection of the repo, manifest or a .claude with content breaks, so the set-up overwrites it without asking (contract: start/setup.md step 1), or its paths print as /tmp/..., which the file tools miss (bit | platform: /tmp paths)
check "inspect: an existing folder, its repo, manifest and .claude" "ASK: $TT/else/app/.claude already has content|target=$TT/else/app exists=yes|family=no|entries: 4|git: root of its own repo|manifest: Cargo.toml" \
    "$(su "$TMP" inspect "$TMP/else/app" | grep -E '^(ASK|target|family|entries|git:|manifest)' | sed -E 's/^(entries: [0-9]+):.*/\1/' | paste -sd'|')"
SH="$TMP/else/shared"; repo "$SH" >/dev/null; mkdir -p "$SH/.claude"; echo '{}' > "$SH/.claude/settings.json"; git -C "$SH" add .claude; git -C "$SH" commit -q -m shared-settings
repo "$TMP/else/group/deep" >/dev/null; repo "$TMP/else/.hidden" >/dev/null
# guards: the nested-repo check goes and the set-up lands inside another project's repo; or a
# .claude/ the code repo tracks is moved into a nested repo unasked; or a folder of repos, one of
# them two folders down, gets one .claude/ serving them all unasked, or the list offers a hidden
# folder's repo as a project (contract: start/setup.md steps 1 and 2 ask on ASK:)
check "inspect: cwd inside another repo, a tracked .claude/, a folder of repos but no hidden one: each asks" "1|1|1" \
    "$(has "^ASK: $TT/else/app/sub is inside the repo $TT/else/app but not its root$" "$(su "$TMP/else/app/sub" inspect)")|$(has "^ASK: the code repo tracks 1 files in $TT/else/shared/.claude: " "$(su "$TMP" inspect "$SH")")|$(has "^ASK: $TT/else holds git repos \(app group/deep shared\): " "$(su "$TMP" inspect "$TMP/else")")"
# guards: . and .. read as bare names, so the set-up targets a folder the user never named (bit)
check "inspect: . is the cwd" "target=$TT/else/app/sub exists=yes" "$(su "$TMP/else/app/sub" inspect . | grep '^target=')"
check "inspect: .. is the cwd's parent" "target=$TT/else/app exists=yes" "$(su "$TMP/else/app/sub" inspect .. | grep '^target=')"

dec() { CHOSE="${CHOSE:-Rust, solo}" WHY='the manifest' REJECTED='none' AFFECTS='project.conf' "$@"; }
mkdir -p "$KIN/demo"
out="$(dec su "$TMP" conf "$KIN/demo" TEST_CMD='cargo test' ISSUES=optional NOPE=1)"
# guards: setup_conf.sh's report changes, or an unknown key is set silently (contract: start/setup.md step 7), or its paths print as /tmp/..., which the file tools miss (platform: Git Bash /tmp paths)
check "conf: wrote, set lines, the unknown key" "wrote $TT/kin/demo/.claude/project.conf|set: TEST_CMD=\"cargo test\"|set: ISSUES=\"optional\"|not in the example, so not set: NOPE" "$(sed -n 1,4p <<<"$out" | paste -sd'|')"
# guards: work/ is half made, or the setup entry is lost, as when append.sh is called after a cd (bit)
check "conf: work/ with traps, the setup entry and issues/" "# Traps|## $(date +%F) - Project setup|**Chose:** Rust, solo|made $TT/kin/demo/.claude/work/issues" \
    "$(cat "$KIN/demo/.claude/work/traps.md")|$(grep -E '^## [0-9]|^\*\*Chose' "$KIN/demo/.claude/work/decisions.md" | tail -2 | paste -sd'|')|$(grep '^made ' <<<"$out")"
# guards: the awk rewrite breaks a line of the project.conf that hooks/lib.sh reads in every session (contract: hooks/lib.sh)
check "conf: a value set with its comment kept, a bare value replaced" 2 "$(grep -cE '^TEST_CMD="cargo test" +# explicit commands|^ISSUES="optional" +# required' "$KIN/demo/.claude/project.conf")"
mkdir -p "$TMP/solo/inner"
# guards: an existing project.conf is overwritten, or a second .claude/ is written inside a folder
# a project above serves when setup_conf.sh runs without the inspect step (safety)
check "conf: existing file stops; a served folder stops, nothing written" "STOP: $TT/kin/demo/.claude/project.conf already exists|STOP: $TT/solo/.claude already serves $TT/solo/inner: a second .claude/ inside it would split that project; add the folder to it (SUB_REPOS) or name a folder outside it|no" \
    "$(dec su "$TMP" conf "$KIN/demo" ISSUES=required)|$(dec su "$TMP" conf "$TMP/solo/inner")|$([[ -e "$TMP/solo/inner/.claude" ]] && echo yes || echo no)"
mkdir -p "$KIN/sh"; out="$(OWNERS='test@example.com tester Tess' dec su "$TMP" conf "$KIN/sh" PEOPLE=shared)"
# guards: a shared setup whose owners.txt comes after the entry, so append.sh's guard stops it or
# the author is guessed, or its note line read as a refusal (contract: decide/append.sh runs
# env_guard and prints a PEOPLE=shared note before `appended to`)
check "conf shared: owners.txt, then the entry by the owner table's name" "wrote $TT/kin/sh/.claude/work/owners.txt|1" \
    "$(grep '^wrote .*owners.txt$' <<<"$out")|$(has "^## $(date +%F) [0-9:]{5} - Tess - Project setup$" "$(cat "$KIN/sh/.claude/work/decisions.md" 2>/dev/null)")"
mkdir -p "$KIN/q"
# guards: a double quote reaches a file every session reads, or a STOP leaves a half-written conf (safety)
check "conf: double quote stops, nothing written" "STOP: TEST_CMD's value holds a double quote: edit that key by hand|no" "$(dec su "$TMP" conf "$KIN/q" 'TEST_CMD=echo "x"')|$([[ -e "$KIN/q/.claude" ]] && echo yes || echo no)"
# guards: an entry append.sh refuses leaves a project.conf and a work/ with no setup entry (safety)
check "conf: a refused entry stops, nothing written" "STOP: the setup entry was not written, so nothing was:|no" \
    "$(CHOSE="a $(printf '\342\200\224') b" dec su "$TMP" conf "$KIN/q" | head -1)|$([[ -e "$KIN/q/.claude" ]] && echo yes || echo no)"

printf '.claude/\n' > "$KIN/demo/.gitignore"; : > "$KIN/demo/main.rs"
out="$(su "$TMP" commit new "$KIN/demo")"
# guards: setup_commit.sh's report lines or the main branch change (contract: start/setup.md step 9 quotes them)
check "commit new: code and docs lines, branch main" "committed <sha> Initial commit: 2 files|committed <sha> Initial working docs: 3 files|main" "$(nosha "$out")|$(git -C "$KIN/demo" symbolic-ref --short HEAD)"
mkdir -p "$KIN/nogi/.claude"; : > "$KIN/nogi/main.rs"
# guards: new on a live repo re-inits it and commits everything in it (safety), or setup_commit.sh's paths print as /tmp/..., which the file tools miss (platform: Git Bash /tmp paths);
# or new or docs runs with no .claude/ line in .gitignore, and the docs reach the code repo (safety)
check "commit new: twice stops; no .claude/ ignore stops new and docs, nothing made" "STOP: $TT/kin/demo is already a git repo: run the retrofit|STOP: $TT/kin/nogi/.gitignore has no .claude/ line: add it (step 6), then run this again|STOP: $TT/kin/nogi/.gitignore has no .claude/ line: add it (step 6), then run this again|no|no" \
    "$(su "$TMP" commit new "$KIN/demo")|$(su "$TMP" commit new "$KIN/nogi")|$(su "$TMP" commit docs "$KIN/nogi")|$([[ -e "$KIN/nogi/.git" ]] && echo yes || echo no)|$([[ -e "$KIN/nogi/.claude/.git" ]] && echo yes || echo no)"
mkdir -p "$KIN/nouser/.claude" "$KIN/ownuser/.claude"; repo "$KIN/ownuser" >/dev/null; printf '.claude/\n' > "$KIN/ownuser/.gitignore"; : > "$KIN/ownuser/.claude/project.conf"
git -C "$KIN/ownuser" config user.name Own; git -C "$KIN/ownuser" config user.email own@example.com
# guards: commits made under no identity, by new or docs, or the identity set globally, or a repo left behind (safety; contract: start/setup.md step 9);
# or a retrofit whose code repo has only a user of its own merges there, then fails the commit in the new .claude/ repo, which reads no config of the code repo (bit)
check "commit new and docs: user unset stops, nothing made; a retrofit's new .claude/ commits as the code repo's own user" "STOP: git user.name or user.email is unset: ask for them; never set them globally|STOP: git user.name or user.email is unset: ask for them; never set them globally|no|no|merged setup into main: <sha> Set up .claude|committed <sha> Initial working docs: 1 files|Own own@example.com" \
    "$(cd "$TMP" && for m in new docs; do env HOME="$FH" GIT_CONFIG_GLOBAL=/dev/null bash "$ROOT_DIR/skills/start/setup_commit.sh" "$m" "$KIN/nouser" 2>&1; done | paste -sd'|')|$([[ -e "$KIN/nouser/.git" ]] && echo yes || echo no)|$([[ -e "$KIN/nouser/.claude/.git" ]] && echo yes || echo no)|$(nosha "$(cd "$TMP" && env HOME="$FH" GIT_CONFIG_GLOBAL=/dev/null bash "$ROOT_DIR/skills/start/setup_commit.sh" retrofit "$KIN/ownuser" .gitignore 2>&1)")|$(git --git-dir="$KIN/ownuser/.claude/.git" log -1 --format='%an %ae' 2>&1)"

R="$TMP/else/app"; rm -rf "$R/.claude/x"; : > "$R/.claude/CLAUDE.md"; : > "$R/stray.txt"
printf 'old\n' > "$R/CLAUDE.md"; git -C "$R" add CLAUDE.md; git -C "$R" commit -q -m root-claude; rm "$R/CLAUDE.md"
# As step 6 leaves it: the merged root CLAUDE.md is ignored as well as removed.
printf 'target/\n/CLAUDE.md\n' > "$R/.gitignore"
repo "$R/.claude" >/dev/null; : > "$R/.claude/mine.md"
out="$(su "$TMP" commit retrofit "$R" .gitignore CLAUDE.md)"
# guards: the setup branch and merge flow breaks: no merge commit, the setup branch left, or the docs not committed (contract: start/setup.md step 9 quotes merged and committed);
# or a .claude/ that was already a repo has the user's own uncommitted files swept into the setup commit (safety)
check "commit retrofit: merged, a merge commit, setup deleted, docs committed, the docs' own file left" "merged setup into main: <sha> Set up .claude|committed <sha> Set up working docs: 1 files|2||?? mine.md" \
    "$(nosha "$out")|$(git -C "$R" log -1 --format=%P | wc -w | tr -d ' ')|$(git -C "$R" branch --list setup)|$(git -C "$R/.claude" status --short)"
# guards: add -A sweeps the user's untracked files into the setup commit (platform: git commit without a pathspec commits the whole index); a merged root CLAUDE.md's removal must join the setup commit, not a staged rm --cached that stops it (bit)
check "commit retrofit: only the named files, root CLAUDE.md removed, the stray left untracked" "$(printf '.gitignore\nCLAUDE.md')|1" "$(git -C "$R" show --name-only --format= HEAD^2)|$(has '^\?\? stray.txt$' "$(git -C "$R" status --short)")"
echo x > "$R/stray.txt"; git -C "$R" add stray.txt
# guards: staged user work joins the setup commit (platform: git commit without a pathspec commits the whole index);
# or a .claude/ the code repo tracks is taken into a nested repo and its new files ignored, unasked (safety)
check "commit retrofit: staged changes stop; a tracked .claude/ stops docs" "STOP: $TT/else/app has staged changes: they would join the setup commit|STOP: the code repo tracks files in $TT/else/shared/.claude: a .claude/ repo of its own would take them and its ignore line hide new ones; keep .claude/ in the code repo, or run again with NEST=yes on the user's explicit choice|no" \
    "$(su "$TMP" commit retrofit "$R" .gitignore)|$(su "$TMP" commit docs "$SH")|$([[ -e "$SH/.claude/.git" ]] && echo yes || echo no)"
# guards: a commit and merge land in the parent repo of a subdirectory (safety)
check "commit retrofit: inside a repo stops" "STOP: $TT/else/app/sub is not the root of a git repo" "$(mkdir -p "$R/sub/.claude"; su "$TMP" commit retrofit "$R/sub" x)"
N="$TMP/else/nogit"; mkdir -p "$N/.claude"; : > "$N/src.rs"; printf '.claude/\n' > "$N/.gitignore"; : > "$N/.claude/CLAUDE.md"
out="$(su "$TMP" commit retrofit "$N" .gitignore)"
printf 'settings.local.json\n' > "$N/.claude/.gitignore"
again="$(su "$TMP" commit retrofit "$N" .gitignore)"
git -C "$N" branch setup
# guards: a code folder with no git can only take new, whose add -A commits the user's files with
# the setup in one commit, or commits the docs (safety); or named files that hold no change, as a
# .gitignore that had its `.claude/` line already, stop the retrofit before the docs commit
# (contract: start/setup.md step 9 quotes `committed`; a run of its own: only a finished retrofit
# leaves them unchanged); or that no-change path passes over a `setup` branch left unmerged and
# reports the set-up as done (safety; a run of its own: the branch must be there with the files unchanged)
check "commit retrofit: no git yet, an import commit of the folder's own files, then the setup alone" "committed <sha> Import existing files: 1 files|merged setup into main: <sha> Set up .claude|committed <sha> Initial working docs: 1 files|src.rs|.gitignore|nothing to commit in $TT/else/nogit: the named files hold no change|committed <sha> Set up working docs: 1 files|STOP: $TT/else/nogit already has a setup branch: merge or delete it, then run this again" \
    "$(nosha "$out")|$(git -C "$N" show --name-only --format= HEAD^1)|$(git -C "$N" show --name-only --format= HEAD^2)|$(nosha "$again")|$(su "$TMP" commit retrofit "$N" .gitignore)"

Q="$TMP/meadow/quick"; mkdir -p "$Q/.claude"; printf '.claude/\n' > "$Q/.gitignore"; printf 'settings.local.json\n' > "$Q/.claude/.gitignore"; : > "$Q/.claude/settings.local.json"; : > "$Q/main.py"
qout="$(dec su "$TMP" conf "$Q" ISSUES=optional >/dev/null; su "$TMP" commit docs "$Q")"
sc "$Q" resolve
# guards: the quick set-up commits in the code folder or takes Claude Code's local settings into
# the docs repo (safety), or leaves a project step 0 cannot go on in, as with ISSUES=required and
# no spec (contract: start/SKILL.md step 0 runs again after setup.md and goes on with step 1)
check "quick set-up: the docs commit alone, local settings left out, then step 0 goes on" "committed <sha> Initial working docs: 4 files|no|no|docs=$TT/meadow/quick/.claude project=$TT/meadow/quick current=work/current parked=work/parked issues=optional tracker=none merge=local|(none)" \
    "$(nosha "$qout")|$([[ -e "$Q/.git" ]] && echo yes || echo no)|$(git -C "$Q/.claude" ls-files settings.local.json | grep -q . && echo yes || echo no)|$(head -1 <<<"$out")|$(task_lines "$out")"
summary
