#!/usr/bin/env bash
# Tests for skills/resolve.sh, every skill's step 0 (through its shim, or for /sweep through
# save/state.sh), and for sweep/list.sh. Run through skills/test.sh.
# This file is resolve.sh's home: other skills' tests assert only what their own scripts add.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
# A fake HOME whose .claude/hooks are the hooks under test; NH has no hooks at all.
FH="$TMP/home"; mkdir -p "$FH/.claude/hooks"; cp "$S"/*.sh "$FH/.claude/hooks/"
NH="$TMP/nohome"; mkdir -p "$NH"
rs() { local d="$1" sk="$2"; shift 2; (cd "$d" && env HOME="$FH" CLAUDE_CONFIG_DIR= "$@" bash "$ROOT_DIR/skills/resolve.sh" "$sk" 2>&1); }
STOP_SAY="Report this line and ask; never cd on your own."
SWEEP_SAY="No working docs can be read here: sweep the conversation alone and say so once; never cd on your own."

# --- a project: the docs line alone, byte for byte as the skills read it
proj "$TMP/ghp" 'TRACKER_CLI=gh' 'TRACKER_REPO=acme/x' 'ISSUES=optional'
# guards: a field of the docs line moves or changes, or something follows it (contract: save/state.sh and every skill read docs=, current=, parked=, repo=)
check "docs line with a repo, nothing after it" "docs=$TT/ghp/.claude project=$TT/ghp current=work/current parked=work/parked issues=optional tracker=gh repo=acme/x merge=local" "$(rs "$TMP/ghp" sweep)"
proj "$TMP/solo" 'PEOPLE=solo' 'TRACKER_CLI=none'
mkdir -p "$TMP/solo/.claude/local"; printf 'sweep addendum\n' > "$TMP/solo/.claude/local/sweep.md"
# guards: resolve.sh stops printing local/<skill>.md, and the addendum goes unread (bit)
check "local/sweep.md follows the docs line" "--- local/sweep.md (wins over this file) ---|sweep addendum" "$(rs "$TMP/solo" sweep | sed 1d | paste -sd'|')"

# --- STOP and NO ENV: the verdict line unchanged, its instruction on the next line
mkdir -p "$TMP/bare"
# guards: the verdict or its instruction line is lost, or /sweep gets save's instruction (bit);
# or /start's SETUP line goes, or reaches another skill, so no folder can be set up from /start (contract: start/SKILL.md step 0 reads SETUP:)
check "STOP: the instruction follows, sweep's own from /sweep; SETUP for start alone" "STOP: no .claude/ above $(tp "$TMP/bare")|$STOP_SAY|SETUP: $TT/bare|STOP: no .claude/ above $(tp "$TMP/bare")|$SWEEP_SAY" "$(rs "$TMP/bare" start | paste -sd'|')|$(rs "$TMP/bare" sweep | paste -sd'|')"
LITE_SAY="No project setup serves this folder: this one file is the whole save; no other doc, commit, push or gh call."
lite1() { rs "$1" "${2:-save}" | head -1; }
# guards: the LITE line moves or another skill sees it, and /save writes or a skill's STOP goes (contract: save/lite.sh, save/SKILL.md, load/SKILL.md read LITE: file=)
check "LITE: save and load in a bare folder, the file then nothing saved; --guard still stops" "LITE: file=$TT/bare/.claude-handoff.md|$LITE_SAY|== .claude-handoff.md|nothing saved here|LITE: file=$TT/bare/.claude-handoff.md|STOP: no .claude/ above $(tp "$TMP/bare")" "$(rs "$TMP/bare" save | paste -sd'|')|$(lite1 "$TMP/bare" load)|$(cd "$TMP/bare" && env HOME="$FH" CLAUDE_CONFIG_DIR= bash "$ROOT_DIR/skills/resolve.sh" --guard save 2>&1 | head -1)"
# guards: the NO ENV stop or its instruction is lost in resolve.sh's pass-through (contract: every skill's step 0)
check "NO ENV: the instruction follows" "NO ENV: neither ~/.claude/hooks/env.sh nor a .claude/hooks/env.sh above $TMP/bare|Nothing can be resolved without env.sh: stop, report this line and make no change and no gh call." "$(rs "$TMP/bare" load HOME="$NH" | grep -v "^bash: " | paste -sd'|')"
mkdir -p "$TMP/fam/.claude" "$TMP/fam/sub"; echo 'PEOPLE=solo' > "$TMP/fam/.claude/project.conf"
# guards: a session at a family root picks a project on its own (bit); or /start offers no set-up
# below a family root, or offers one at the root itself, whose project.conf is the family's (contract: start/SKILL.md step 0 reads SETUP:)
FAM_STOP="STOP: $(tp "$TMP/fam/.claude") has no work/: a family root, not a project. cd into a project (one with its own .claude/work/), or set up a new project with its own .claude/work/"
check "STOP family root; SETUP below it, none at it" "$FAM_STOP|$STOP_SAY|SETUP: $TT/fam/sub|$FAM_STOP|$STOP_SAY" "$(rs "$TMP/fam/sub" start | paste -sd'|')|$(rs "$TMP/fam" start | paste -sd'|')"
repo "$TMP/fam/gitkid"; mkdir -p "$TMP/fam/gitkid/deep" "$TMP/fam/.claude/inside" "$TMP/loose/.claude"
: > "$TMP/loose/.claude/settings.local.json"
git -C "$TMP/fam/gitkid" worktree add -q -b wt-b "$TMP/fam-wt" 2>/dev/null
# guards: light mode at a family root or inside its .claude picks a project, or below it writes beside the working dir instead of the git toplevel, or into a linked worktree (contract: load/SKILL.md step 0 LITE)
# guards: a .claude holding only settings.local.json read as a family root, so that folder can take no handoff (contract: load/SKILL.md step 0 LITE)
check "LITE below a family root at the folder or git toplevel, the main checkout from a worktree, beside a bare .claude; STOP at the root and inside its .claude" "LITE: file=$TT/fam/sub/.claude-handoff.md|LITE: file=$TT/fam/gitkid/.claude-handoff.md|LITE: file=$TT/fam/gitkid/.claude-handoff.md|LITE: file=$TT/loose/.claude-handoff.md|$FAM_STOP|$FAM_STOP" "$(lite1 "$TMP/fam/sub")|$(lite1 "$TMP/fam/gitkid/deep")|$(lite1 "$TMP/fam-wt")|$(lite1 "$TMP/loose" load)|$(lite1 "$TMP/fam")|$(lite1 "$TMP/fam/.claude/inside")"
git -C "$TMP/fam/gitkid" worktree remove --force "$TMP/fam-wt"
mkdir -p "$FH/kid" "$TMP/wthold/.worktrees"; printf '%s\n' "$TMP/wthold/.worktrees" > "$FH/.claude/worktrees-root"
# guards: a handoff written into the home folder or a filesystem root, which is no one project's,
# or a project set up from /start there, inside a .claude/, or in a folder holding only the worktree root (safety)
check "LITE refused at home and at the filesystem root; a folder below home is light; SETUP refused at home, inside a .claude/ and at a worktree root's folder" "STOP: no light-mode handoff at $(tp "$FH"): the home folder and a filesystem root are not one project's folder|$STOP_SAY|STOP: no light-mode handoff at $(tp /): the home folder and a filesystem root are not one project's folder|LITE: file=$TT/home/kid/.claude-handoff.md|SETUP: refused: $(tp "$FH") is the home folder or a filesystem root, never one project's folder|SETUP: refused: $TT/loose/.claude is inside a .claude/: name the folder that holds it|SETUP: refused: $TT/wthold holds nothing but this machine's worktree root $TT/wthold/.worktrees: name a project's folder" \
    "$(rs "$FH" save | paste -sd'|')|$(lite1 / load)|$(lite1 "$FH/kid")|$(rs "$FH" start | tail -1)|$(rs "$TMP/loose/.claude" start | tail -1)|$(rs "$TMP/wthold" start | tail -1)"
rm "$FH/.claude/worktrees-root"
proj "$TMP/shared" 'PEOPLE=shared'
printf 'someone@example.com\tbob\tBob B\n' > "$TMP/shared/.claude/work/owners.txt"
out="$(rs "$TMP/shared" park | paste -sd'|')"
printf 'test@example.com\talice\tAlice\n' >> "$TMP/shared/.claude/work/owners.txt"
# guards: a shared save writes into no owner's or the wrong owner's work/ (contract: save/SKILL.md never write another owner's work/)
check "shared: STOP for an unknown owner; a known owner's own current and parked" "STOP: git user.email 'test@example.com' is not in work/owners.txt|$STOP_SAY|1" "$out|$(has '^docs=.* current=work/alice/current parked=work/alice/parked ' "$(rs "$TMP/shared" save)")"

# --- sub-repo shape: root/.claude, RepoA (origin), RepoB (none), RepoC (none) with .claude -> ../.claude
R="$TMP/root"; mkdir -p "$R/.claude/work/RepoA/current" "$R/RepoA" "$R/RepoB" "$R/RepoC"
repo "$R/.claude"; repo "$R/RepoA"; repo "$R/RepoB"; repo "$R/RepoC"
git -C "$R/RepoA" remote add origin https://github.com/acme/RepoA.git
for r in RepoA RepoB RepoC; do (cd "$R/$r" && link ../.claude .claude); done
printf 'SUB_REPOS="RepoA RepoB RepoC"\nWORK_PER_REPO=yes\nTRACKER_CLI=gh\nISSUES=optional\n' > "$R/.claude/project.conf"
# guards: a session at a per-repo root picks a repo on its own (bit)
check "STOP at a per-repo root" "STOP: cd into one of: RepoA RepoB RepoC|$STOP_SAY" "$(rs "$R" done | paste -sd'|')"
# guards: TRACKER_REPO from the sub-repo's origin breaks, and gh -R names the wrong repo (contract: a skill's gh -R takes the docs line's repo=, a script's takes TRACKER_REPO)
check "sub-repo with an origin: no repo=NONE line" "docs=$TT/root/RepoA/.claude project=$TT/root/RepoA current=work/RepoA/current parked=work/RepoA/parked issues=optional tracker=gh repo=acme/RepoA merge=local" "$(rs "$R/RepoA" save)"
# guards: a repo=NONE line reaches gh -R without the no-gh instruction (bit)
check "repo=NONE: the docs line unchanged, then no gh call; cd into the sub-repos with an origin" "docs=$TT/root/RepoB/.claude project=$TT/root/RepoB current=work/RepoB/current parked=work/RepoB/parked issues=optional tracker=gh repo=NONE (cd into a sub-repo with an origin before any gh call) merge=local|repo=NONE: no gh call, with -R or without; cd into one of: RepoA" "$(rs "$R/RepoB" save | paste -sd'|')"
proj "$TMP/norepo" 'TRACKER_CLI=gh' 'ISSUES=optional'
# guards: an empty TRACKER_REPO loses the ask-which-repo branch, and gh guesses the repo (contract: the skills obey the repo=NONE line, as decide/SKILL.md and load/SKILL.md say)
check "repo=NONE without SUB_REPOS" "repo=NONE: no gh call, with -R or without; TRACKER_REPO is empty in project.conf, so ask which repo the issues live on" "$(rs "$TMP/norepo" save | sed -n 2p)"

# --- list.sh: the list as a tool result, its lines validated
LP="$TMP/listproj"; proj "$LP" 'PEOPLE=solo'
ls1() { printf -- "$1" | (cd "$LP" && env HOME="$FH" CLAUDE_CONFIG_DIR= bash "$ROOT_DIR/skills/sweep/list.sh" 2>&1); }
# guards: the header or the order changes, and save/SKILL.md routes the lines under == sweep wrong (contract: save/SKILL.md step 3)
check "list: the header, then the lines, Settled first, then by kind" "mode=standalone|== sweep (4 threads)|Settled: the table has 7 rows, not 8 (guide.md:12) -> fixed in guide.md|Decision: rename load_all (src/io.sh:40) -> unanswered: rename it as its own task|Action: add the /export line to guide.md -> record it|Trap: sed -i turns a CRLF file LF -> unanswered: record it with /trap|0" "$( (ls1 'Trap: sed -i turns a CRLF file LF -> unanswered: record it with /trap\nAction: add the /export line to guide.md -> record it\nDecision: rename load_all (src/io.sh:40) -> unanswered: rename it as its own task\nSettled: the table has 7 rows, not 8 (guide.md:12) -> fixed in guide.md\n'; echo "$?") | paste -sd'|')"
# guards: an empty or blank list exits 1 or prints no header (contract: save/SKILL.md == sweep (0 threads))
check "list: no lines, or blank lines alone, is nothing missed" "mode=standalone|== sweep (0 threads)|nothing missed|0|mode=standalone|== sweep (0 threads)|nothing missed|0" "$( (ls1 ''; echo "$?"; ls1 '\n  \n'; echo "$?") | paste -sd'|')"
# guards: CRs survive into the list (platform: CRLF input)
check "list: CRLF input, leading spaces and no final newline" "mode=standalone|== sweep (2 threads)|Settled: a -> b|Action: c -> unanswered: d" "$(ls1 '  Action: c -> unanswered: d\r\n\r\nSettled: a -> b\r' | paste -sd'|')"
# guards: a malformed thread is listed and misrouted (contract: save/SKILL.md routes each kind)
check "list: a bad line prints BAD LINE, no list, exit 1" "BAD LINE: - Decision: x -> y|BAD LINE: Action: x -> unanswered|BAD LINE: Question: x -> y|BAD LINE: Settled: no arrow here|Rewrite each as <kind>: <thread> -> <answer, or unanswered: <recommendation>>, kind Settled, Decision, Action or Trap, and run the block again; no list was printed.|1" "$( (ls1 '- Decision: x -> y\nAction: x -> unanswered\nQuestion: x -> y\nSettled: no arrow here\nTrap: fine -> unanswered: ok\n'; echo "$?") | paste -sd'|')"
mkdir -p "$TMP/solo/.claude/work/artifacts"; printf 'page\n' > "$TMP/solo/.claude/work/artifacts/page.html"; printf '# Plan: p\n' > "$TMP/solo/.claude/work/current/plan.md"
: > "$TMP/solo/.claude/notes"
sin='Action: work/artifacts/page.html is untracked -> unanswered: archive it\nSettled: a -> b\nDecision: the cache in work/current/plan.md:3 -> unanswered: disk\nDecision: keep the notes column -> unanswered: keep it\n'
sl() { printf "$sin" | (cd "$TMP/solo" && env HOME="$FH" CLAUDE_CONFIG_DIR= "$@" bash "$ROOT_DIR/skills/sweep/list.sh" 2>&1) | paste -sd'|'; }
out="$(sl)"
# guards: a thread drawn from an untracked working doc reaches /save as a thread (bit)
# guards: a thread citing the task's own plan, untracked until the first /save after /start, is dropped and never asked (bit)
# guards: an untracked file with a short name drops every thread using the word, and the thread is lost (safety); or the dry run
# that filters threads before they are asked lists them as kept (contract: sweep/SKILL.md step 3)
check "list: a thread naming an untracked docs file is DROPPED above the list, not counted; the untracked current/plan.md and a bare word stay; DRY shows the drop alone" "DROPPED: Action: work/artifacts/page.html is untracked -> unanswered: archive it|Each names a file untracked in the working docs: never a thread, /save commits it; not in the list below.|mode=standalone|== sweep (3 threads)|Settled: a -> b|Decision: the cache in work/current/plan.md:3 -> unanswered: disk|Decision: keep the notes column -> unanswered: keep it#DROPPED: Action: work/artifacts/page.html is untracked -> unanswered: archive it|dry run: 3 threads kept; ask only those, then run the block without DRY" "$out#$(sl DRY=1)"
rm "$TMP/solo/.claude/notes"
lm() { printf 'Action: x -> unanswered: y\n' | (cd "$LP" && env HOME="$FH" CLAUDE_CONFIG_DIR= MODE="$1" bash "$ROOT_DIR/skills/sweep/list.sh" 2>&1); echo "rc=$?"; }
# guards: the mode the caller passed is lost, so /sweep asks inside /done or ends the turn inside /save, or the route table is not printed (contract: sweep/SKILL.md step 4 keys on mode=)
# The standalone run's lack of a route table is in the whole-output check of the first list case above.
check "list: MODE echoed, the route under a caller's list; an unknown MODE is BAD MODE, exit 1" "mode=done|== sweep (1 threads)|Action: x -> unanswered: y|== route (mode=done)|plan task: - [ ] x (sweep, recommended: y)|rc=0|BAD MODE: inside /done; MODE is save, light, done or empty, the Skill argument /sweep was given; no list was printed.|rc=1" "$(lm done | paste -sd'|')|$(lm 'inside /done' | paste -sd'|')"

# --- step 0 is not optional: in a session, list.sh prints nothing until state.sh has run in it
sl() { printf 'Settled: a -> b\n' | env TMPDIR="$TMP" CLAUDE_CODE_SESSION_ID="$1" bash "$ROOT_DIR/skills/sweep/list.sh" 2>&1; echo "rc=$?"; }
out="$(sl s-1)"
# guards: a sweep built on /load's output alone prints a list, or the refusal stops naming step 0's block (bit)
check "list: no state.sh in this session is STEP 0 NOT RUN naming step 0's block, no list, exit 1" "STEP 0 NOT RUN: this session never ran save/state.sh, so no list was printed.|1|0|rc=1" "$(grep -oE '^STEP 0 NOT RUN: [^,]*,[^.]*\.' <<<"$out")|$(has 'Run step 0, bash ".*/sweep/\.\./save/state\.sh" sweep, read' "$out")|$(has '^== sweep' "$out")|$(tail -1 <<<"$out")"
(cd "$TMP/solo" && env HOME="$FH" CLAUDE_CONFIG_DIR= TMPDIR="$TMP" CLAUDE_CODE_SESSION_ID=s-1 bash "$ROOT_DIR/skills/save/state.sh" sweep >/dev/null 2>&1)
(cd "$TMP/bare" && env HOME="$FH" CLAUDE_CONFIG_DIR= TMPDIR="$TMP" CLAUDE_CODE_SESSION_ID=s-3 bash "$ROOT_DIR/skills/save/state.sh" >/dev/null 2>&1)
# guards: the stamp name differs between state.sh and list.sh, leaks across sessions, or moves below state.sh's early exit on a STOP (bit)
check "list: state.sh in the same session, even a LITE from /save's, lets the list through; another session's does not" "mode=standalone|== sweep (1 threads)|Settled: a -> b|rc=0|rc=1|rc=0" "$(sl s-1 | paste -sd'|')|$(sl s-2 | tail -1)|$(sl s-3 | tail -1)"

summary
