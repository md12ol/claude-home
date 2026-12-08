#!/usr/bin/env bash
# Tests for the /save scripts beside this file: run through skills/test.sh, or alone from any dir.
# resolve.sh's verdicts are tested in sweep/tests.sh; here only what state.sh adds to them.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"

# A fake HOME with a copy of the hooks, so the scripts' ~/.claude/hooks/env.sh lookup needs no install.
export HOME="$TMP/home"
mkdir -p "$HOME/.claude" && cp -r "$S" "$HOME/.claude/hooks"
mkdir -p "$TMP/nowhere"
pl() { (. "$ROOT_DIR/skills/save/planlib.sh"; "$@"); }

# --- state.sh with the plan branch in a linked worktree: its status and markers, labelled with its path
worktree_section() {
proj "$TMP/pw" 'PEOPLE=solo'; echo .claude > "$TMP/pw/.git/info/exclude"; W="$TMP/wt5"
printf '# Plan: #5 Feat\n\n- [ ] Create branch `5-feat`\n' > "$TMP/pw/.claude/work/current/plan.md"
git -C "$TMP/pw" worktree add -q -b 5-feat "$W" 2>/dev/null
echo f > "$W/f"; git -C "$W" add f; git -C "$W" commit -q -m f; echo g >> "$W/f"
echo '// TEMPORARY (2026-10-01, #5) drop' > "$W/tmp.rs"; git -C "$W" add tmp.rs
out="$(cd "$W" && run_skill_env save state)"
# guards: from a worktree, state.sh reports one checkout only, or drops the worktree's changes and markers (bit)
check "state worktree: the main checkout, the worktree's header, status and labelled markers, from both" "1|1|1|1|-- $TT/wt5 (5-feat)|tmp.rs:1:// TEMPORARY (2026-10-01, #5) drop|1" "$(has "^== $TT/pw \(main\)$" "$out")|$(has "^== $TT/wt5 \(5-feat\) plan branch worktree of $TT/pw$" "$out")|$(has '^ M f$' "$out")|$(has '^A  tmp.rs$' "$out")|$(grep -A1 -F -- "-- $TT/wt5" <<<"$out" | paste -sd'|')|$(cd "$TMP/pw" && has "^== $TT/wt5 \(5-feat\) plan branch worktree of " "$(run_skill_env save state)")"
git -C "$W" commit -q -m marker; git -C "$TMP/pw" worktree remove --force "$W"
out="$(cd "$TMP/pw" && run_skill_env save state)"
# guards: markers on a plan branch no checkout holds go unseen by the /done gate (bit)
check "state: a plan branch no checkout holds, grepped as a tree, no worktree header" "-- $TT/pw branch 5-feat|5-feat:tmp.rs:1:// TEMPORARY (2026-10-01, #5) drop|0" "$(grep -A1 -F -- "-- $TT/pw branch" <<<"$out" | paste -sd'|')|$(has 'plan branch worktree' "$out")"
}

# --- lite.sh: the one file a light-mode save writes
lite_section() {
L="$TMP/widget"; mkdir -p "$L"; today="$(date +%F)"
input() { printf '## Where things stand\nstate %s\n## Start here\nrun it\n## Open items\n- one\n## Log\n%s\n' "$1" "$2"; }
lt() { (cd "$L" && run_skill_env save lite); }
hf="$L/.claude-handoff.md"
out="$(input a first | lt)"
# guards: the sections or the first log entry change shape, or the save leaves a second file behind (contract: load/SKILL.md reports these sections | safety: one file only)
check "lite: the saved line, the file's sections, the one file written" "saved: $TT/widget/.claude-handoff.md (1 log entries)|# Handoff: $today, widget|## Where things stand|state a|- $today: first|.claude-handoff.md" "$out|$(sed -n 1p "$hf")|$(sed -n 3p "$hf")|$(sed -n 5p "$hf")|$(tail -1 "$hf")|$(ls -A "$L")"
for i in $(seq 2 25); do printf -- '- 2026-01-01: old %s\n' "$i"; done >"$TMP/old"
{ sed -n '1,/^## Log$/p' "$hf"; echo; cat "$TMP/old"; } | sed 's/$/\r/' >"$TMP/crlf"; cp "$TMP/crlf" "$hf"
out="$(input b second | lt)"
plain="$(tr -d '\r' <"$hf")"
# guards: a save flips the file's line endings, keeps the old top sections, or grows the Log past its cap (platform: CRLF | contract: Log capped at 20, newest first)
check "lite: a CRLF file stays CRLF, top rewritten, the new entry first, cut to 20" "saved: $TT/widget/.claude-handoff.md (20 log entries)|0|1|- $today: second|- 2026-01-01: old 20" "$out|$(grep -cvU $'\r$' "$hf")|$(has '^state b$' "$plain")|$(sed -n '/^## Log$/,$p' <<<"$plain" | sed -n 3p)|$(tail -1 <<<"$plain")"
cp "$hf" "$TMP/before"
out="$(printf '## Where things stand\nx\n## Start here\ny\n## Open items\n- z\n## Log\none\ntwo\n' | lt; echo "rc=$?")"
proj "$TMP/lp" 'PEOPLE=solo'
out2="$(input a b | (cd "$TMP/lp" && run_skill_env save lite); echo "rc=$?")"
# guards: a bad section overwrites the file, or lite.sh writes in a folder with a full setup, where normal mode wins (safety)
check "lite: bad input and a full setup write nothing, exit 1" "BAD INPUT: the Log section is one line; nothing written|rc=1|same|NOT LIGHT: docs=$TT/lp/.claude project=$TT/lp current=work/current parked=work/parked issues=required tracker=none merge=local|rc=1|absent" "$(paste -sd'|' <<<"$out")|$(cmp -s "$hf" "$TMP/before" && echo same)|$(paste -sd'|' <<<"$out2")|$([[ -e "$TMP/lp/.claude-handoff.md" ]] || echo absent)"
}

# --- state.sh: a work/issues.md entry the plan names is removed once a merge commit holds the branch
issues_section() {
proj "$TMP/pi" 'PEOPLE=solo' 'TRACKER_CLI=gh' 'TRACKER_FIRST=no'
printf '# Issues\n\n### Loose note\n- z\n\n## Parked: noticed\n\n### <what was noticed>\n\n### Other finding\n- x\n\n### help.txt shows "no file given" twice\n- y\n' > "$TMP/pi/.claude/work/issues.md"
printf '# Plan: Fix the text\n\nFrom the Parked entry "help.txt shows\n'"'"'no file given'"'"' twice". No other finding is in scope. Then "Loose note".\n\n- [x] Create branch `fix-text`\n' > "$TMP/pi/.claude/work/current/plan.md"
git -C "$TMP/pi" branch fix-text
# guards: merged_by falls back to ancestry, calls untouched work merged, and the save deletes an open finding (safety)
check "planlib: a branch with no commits of its own is not merged" "" "$(pl merged_by "$TMP/pi" fix-text)"
git -C "$TMP/pi" checkout -q fix-text; git -C "$TMP/pi" commit -q --allow-empty -m fix; git -C "$TMP/pi" checkout -q main
git -C "$TMP/pi" commit -q --allow-empty -m other
git -C "$TMP/pi" merge -q --no-ff -m merge fix-text
named() { (cd "$TMP/pi" && run_skill_env save state) | sed -n '/^== work\/issues.md entries the plan names$/,/^== /p' | sed '1d;$d'; }
# guards: the plan-named Parked entry is not matched across quotes, wrapping and case, and is left for /done (bit);
# or a short title the plan only mentions in passing ("other finding") is deleted as done (safety)
# guards: an entry above the first tier heading is dropped, its empty tier merged away by a read split on tabs, and is left for /done (platform: a bash read with IFS set to tab merges empty TSV fields)
why="remove it in this save: fix-text is merged into main in $TT/pi (merge $(git -C "$TMP/pi" rev-parse --short=7 HEAD))"
check "state named: merged by a merge commit, remove" "3: Loose note -> $why
13: help.txt shows \"no file given\" twice (Parked) -> $why" "$(named)"
}

# --- commit.sh on a shared project: only the owner's work/ is committed
shared_commit_section() {
proj "$TMP/sh2" 'PEOPLE=shared'
printf 'test@example.com alice Alice\nbob@example.com bob Bob\n' > "$TMP/sh2/.claude/work/owners.txt"
mkdir -p "$TMP/sh2/.claude/work/alice/current" "$TMP/sh2/.claude/work/bob/current"
printf '# Plan: A\n' > "$TMP/sh2/.claude/work/alice/current/plan.md"; printf '# Plan: B\n' > "$TMP/sh2/.claude/work/bob/current/plan.md"
printf '# Decisions\n' > "$TMP/sh2/.claude/work/decisions.md"; echo stray > "$TMP/sh2/.claude/stray.md"
git -C "$TMP/sh2/.claude" add work/bob/current/plan.md
out="$(cd "$TMP/sh2" && MSG="alice only" run_skill_env save commit)"
# guards: another owner's directory, staged beforehand or not, a stray file or owners.txt enters a shared save's commit (safety: save/SKILL.md never write another owner's work/)
check "commit shared: the save line; only the owner's work/ and work/*.md committed" "1|work/alice/current/plan.md work/decisions.md|work/bob/current/plan.md" "$(has '^save: [0-9a-f]{7,}$' "$out")|$(git -C "$TMP/sh2/.claude" show --name-only --format= HEAD | sort | paste -sd' ')|$(git -C "$TMP/sh2/.claude" diff --cached --name-only)"
git -C "$TMP/sh2/.claude" reset -q -- work/bob
mkdir -p "$TMP/sh2/.claude/local"; printf '# Save\n\n- **Step 8, Commit the docs repo.** Replace the step.\n' > "$TMP/sh2/.claude/local/save.md"
echo more >> "$TMP/sh2/.claude/work/alice/current/plan.md"
out="$(cd "$TMP/sh2" && MSG=x run_skill_env save commit; echo "rc=$?")"
printf '# Save\n\n**Replace step 8 (Commit the docs repo):** commit by hand.\n' > "$TMP/sh2/.claude/local/save.md"
out+="|$(cd "$TMP/sh2" && MSG=x run_skill_env save commit; echo "rc=$?")"
# guards: a project's addendum replacing step 8 skipped, and commit.sh stages what the addendum keeps out (bit)
# guards: an addendum headed `Replace step 8` is missed and git add -A skips its audit and push (bit)
check "commit: an addendum replacing step 8, either form, stops it, nothing staged" "STOP: local/save.md:3 replaces step 8; run its commands instead, nothing committed|rc=1|STOP: local/save.md:3 replaces step 8; run its commands instead, nothing committed|rc=1|" "$(paste -sd'|' <<<"$out")|$(git -C "$TMP/sh2/.claude" diff --cached --name-only)"
rm -r "$TMP/sh2/.claude/local"
GE=(GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.email GIT_CONFIG_VALUE_0=eve@example.com)
out="$(cd "$TMP/sh2" && MSG=x run_skill_env save commit "${GE[@]}"; echo "rc=$?"; SLUG=x run_skill_env done commit "${GE[@]}"; echo "rc=$?")"
# guards: an empty OWNER_DIR in a shared project stages work/ itself, every owner's directory with it (bit | safety)
check "commit shared: an owner not in owners.txt stops save's and done's commit, nothing staged" "STOP: git user.email 'eve@example.com' is not in work/owners.txt; nothing committed|rc=1|STOP: git user.email 'eve@example.com' is not in work/owners.txt; nothing committed|rc=1|" "$(paste -sd'|' <<<"$out")|$(git -C "$TMP/sh2/.claude" diff --cached --name-only)"
rm "$TMP/sh2/.claude/work/decisions.md"; git -C "$TMP/sh2/.claude" rm -q --cached work/decisions.md; git -C "$TMP/sh2/.claude" commit -q -m "drop decisions"
echo more >> "$TMP/sh2/.claude/work/alice/current/plan.md"
(cd "$TMP/sh2" && MSG="no work/*.md left" run_skill_env save commit >/dev/null)
# guards: the per-pathspec adds are folded into one git add, which stages nothing when one pathspec misses, and the save silently commits nothing (safety: save/commit.sh per-pathspec add)
check "commit shared: the owner's change is committed when no work/*.md matches" "work/alice/current/plan.md" "$(git -C "$TMP/sh2/.claude" show --name-only --format= HEAD)"
printf '#!/bin/sh\necho refused by hook\nexit 1\n' > "$TMP/sh2/.claude/.git/hooks/pre-commit"; chmod +x "$TMP/sh2/.claude/.git/hooks/pre-commit"
echo more >> "$TMP/sh2/.claude/work/alice/current/plan.md"
# guards: a failed commit is printed as save: <old HEAD>, a false save line for the /done gate (contract: done/gate-scan.sh)
check "commit: a refusing hook" "save: not committed (refused by hook)" "$(cd "$TMP/sh2" && MSG=x run_skill_env save commit | grep '^save:')"
}

# --- edit.sh: a tick or a result line keeps the plan's line endings
edit_section() {
PL="$TMP/crlf-plan.md"
printf '# Plan: X\r\n\r\n- [ ] Create branch `x`\r\n- [ ] Fix the parser\r\n  Verify by: tests pass\r\n- [~] Update docs (unverified since 2026-10-01)\r\n\r\n## Open questions\r\n' > "$PL"
crs() { echo "$(wc -l < "$1" | tr -d ' ') $(tr -cd '\r' < "$1" | wc -c | tr -d ' ')"; }
# guards: the rewrite drops CRs, or awk -v eats a Windows path's backslashes (platform: sed -i turns CRLF to LF)
check "edit: MARK x with a backslash note, a CR kept on every line" "MARKED 4: - [x] Fix the parser (12 pass, C:\\tmp\\log)|kept: CRLF line endings|8 8" "$(PLAN="$PL" MATCH='Fix the parser' MARK=x NOTE='(12 pass, C:\tmp\log)' run_skill_env save edit | paste -sd'|')|$(crs "$PL")"
# guards: an appended line lacks its CR or lands outside its task (platform: CRLF)
check "edit: APPEND under the task's continuation lines with a CR; MATCH '' appends at the end" "APPENDED 6:   Result: parser fixed|kept: CRLF line endings|  Verify by: tests pass|  Result: parser fixed|9 9|APPENDED 10: - [ ] New work|10 10" "$(PLAN="$PL" MATCH='Fix the parser' APPEND='Result: parser fixed' run_skill_env save edit | paste -sd'|')|$(sed -n 5,6p "$PL" | tr -d '\r' | paste -sd'|')|$(crs "$PL")|$(PLAN="$PL" MATCH='' APPEND='- [ ] New work' run_skill_env save edit | head -n1)|$(crs "$PL")"
before="$(md5sum < "$PL")"
out="$(PLAN="$PL" MATCH='e' MARK=x run_skill_env save edit)"; rc=$?
# guards: edit.sh ticks a task on a guess, a false [x], or changes the plan on a refusal (safety: save/SKILL.md routes NO MATCH and AMBIGUOUS)
check "edit: AMBIGUOUS lists the candidates, NO MATCH, both exit 1 and change nothing" "AMBIGUOUS: 4 task lines in $PL hold 'e'; nothing changed|  3:- [ ] Create branch \`x\`|1|NO MATCH: no task line in $PL holds 'Open questions'; nothing changed|1|$before" "$(head -n2 <<<"$out" | paste -sd'|')|$rc|$( (PLAN="$PL" MATCH='Open questions' MARK=x run_skill_env save edit; echo "$?") | paste -sd'|')|$(md5sum < "$PL")"
printf '# Plan: Y\n\n1. [ ] First\n2. [ ] Second C:\\dir\n' > "$TMP/lf-plan.md"
# guards: the rewrite writes CRLF into an LF plan, or misindents under a numbered task, or a MATCH naming a Windows path finds no task because awk -v ate its backslashes (platform: an LF file gaining CRs)
check "edit: an LF plan stays LF; numbered tasks mark and append" "MARKED 4: 2. [x] Second C:\\dir|kept: LF line endings|4 0|APPENDED 4:    Result: ok" "$(PLAN="$TMP/lf-plan.md" MATCH='Second C:\dir' MARK=x run_skill_env save edit | paste -sd'|')|$(crs "$TMP/lf-plan.md")|$(PLAN="$TMP/lf-plan.md" MATCH=First APPEND='Result: ok' run_skill_env save edit | head -n1)"
}

# --- state.sh: one run reports the resolve line, both repos, the plan's branch and the machine stamp
proj "$TMP/p1" 'PEOPLE=solo' 'MACHINES=multi'
par lite_section; par worktree_section; par issues_section; par shared_commit_section; par edit_section
printf '# Plan: X\n\n- [x] Create branch `7-task`\n' > "$TMP/p1/.claude/work/current/plan.md"
git -C "$TMP/p1" branch 7-task
mkdir -p "$TMP/p1/.claude/local" && printf 'sweep addendum\n' > "$TMP/p1/.claude/local/sweep.md"
cd "$TMP/p1" && capture save state; cd "$TMP" || exit 1
def_sweep="$(has 'sweep addendum' "$out")"
head1="$(git -C "$TMP/p1" rev-parse --short HEAD)"
# guards: state.sh prints something before the docs= verdict or drops it, or loses a repo header (contract: save/state.sh and save/SKILL.md step 0 read line 1)
# guards: the branch list goes back to the checked-out branch only, and the handoff says the task branch does not exist (bit)
check "state: the docs line first, then the code and docs repo headers; the plan's branch present though not checked out" "docs=$TT/p1/.claude project=$TT/p1 current=work/current parked=work/parked issues=required tracker=none merge=local|1|1|== plan branch: 7-task|present in $TT/p1" "$(head -n1 <<<"$out")|$(has "^== $TT/p1 \(main\)$" "$out")|$(has "^== $TT/p1/.claude \(main\)$" "$out")|$(grep -A1 '^== plan branch' <<<"$out" | paste -sd'|')"
git -C "$TMP/p1" branch -q -D 7-task
# guards: state.sh stops printing the **Machine:** line that park/stamp.sh and load/unpark.sh parse (bit)
check "state: the machine stamp under its header, last, naming the code HEAD" "== machine stamp|1" "$(tail -n2 <<<"$out" | head -n1)|$(has "^\*\*Machine:\*\* [^ ]+ - saved [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} - $head1$" "$out")"
printf 'PEOPLE=solo\n' > "$TMP/p1/.claude/project.conf"; env_forget
rm "$TMP/p1/.claude/work/current/plan.md"

# guards: state.sh carries on past a NO ENV verdict and runs git in the wrong place (contract: save/state.sh stops unless line 1 is docs=)
out="$(cd "$TMP/nowhere" && run_skill save state HOME="$TMP/nohome" CLAUDE_CONFIG_DIR=)"
check "state: NO ENV, and no state after it" "1|0" "$(has '^NO ENV: neither ~/.claude/hooks/env.sh nor a .claude/hooks/env.sh above ' "$out")|$(has '^== ' "$out")"

# guards: pwd -P of a sub-repo's linked .claude resolves wrong, and the other repos drop out (platform: a linked .claude resolves to its target, the sub-repo shape)
proj "$TMP/sub" 'SUB_REPOS="RepoA RepoB"' 'WORK_PER_REPO=yes'
mkdir -p "$TMP/sub/RepoA" "$TMP/sub/RepoB"; repo "$TMP/sub/RepoA" >/dev/null; repo "$TMP/sub/RepoB" >/dev/null
(cd "$TMP/sub/RepoA" && link ../.claude .claude) 2>/dev/null
check "state: SUB_REPOS lists every repo" 2 "$(cd "$TMP/sub/RepoA" && has "^== $TT/sub/Repo[AB] \(main\)$" "$(run_skill_env save state)")"

# --- planlib: the plan's branch and issue, read by done/branch.sh, merge.sh and archive.sh
# guards: the parser misses the bold Branch: form, and /done merges or deletes the wrong branch (safety)
printf '# Plan: X\n**Branch:** `7-task`\n\n- [x] Branch `7-task` created\n' > "$TMP/bold.md"
check "planlib: a bold Branch: line" "7-task" "$(pl plan_branch "$TMP/bold.md")"
# guards: plan_issue reads a #<n> named in passing, and archive.sh closes the wrong issue (safety)
printf '# Plan: #12 Measure it\n' > "$TMP/own.md"; printf '# Plan: stop the crash from #12 recurring\n' > "$TMP/passing.md"
check "planlib: #12 opening the heading is the plan's issue; one in passing is none" "12|" "$(pl plan_issue "$TMP/own.md")|$(pl plan_issue "$TMP/passing.md")"
# guards: _plan_heading stops reading the ` - ` and em dash headings, so read.sh shows no issue and /done closes none (bit)
printf '# Plan - #8 Older dash heading\n' > "$TMP/dash.md"; printf '# Plan \342\200\224 #9 Older em dash heading\n' > "$TMP/emdash.md"
check "planlib: a dash or em dash heading still names its issue" "8|9" "$(pl plan_issue "$TMP/dash.md")|$(pl plan_issue "$TMP/emdash.md")"

# --- state.sh [skill]: a standalone /sweep gets its own addendum
# guards: state.sh stops passing its skill to resolve.sh, so /sweep reads save's addendum (bit)
st() { bash "$ROOT_DIR/skills/save/state.sh" "$@" 2>&1; }
out="$(cd "$TMP/p1" && st sweep)"
# The default run's half is the capture above, made with local/sweep.md already in place.
check "state sweep: local/sweep.md, then the state; a default run omits it" "1|1|1|0" "$(has '^--- local/sweep.md \(wins over this file\) ---$' "$out")|$(has '^sweep addendum$' "$out")|$(has "^== $TT/p1 \(main\)$" "$out")|$def_sweep"
rm -r "$TMP/p1/.claude/local"

# --- commit.sh
mkdir -p "$TMP/ng/.claude/work/current"; echo 'PEOPLE=solo' > "$TMP/ng/.claude/project.conf"
repo "$TMP/cr" >/dev/null; mkdir -p "$TMP/cr/.claude/work/current"; echo 'PEOPLE=solo' > "$TMP/cr/.claude/project.conf"
git -C "$TMP/cr" add .claude; git -C "$TMP/cr" commit -q -m docs; echo note > "$TMP/cr/.claude/notes.md"
repo "$TMP/cri" >/dev/null; mkdir -p "$TMP/cri/.claude/work"; echo 'PEOPLE=solo' > "$TMP/cri/.claude/project.conf"; echo .claude/work/ > "$TMP/cri/.gitignore"
git -C "$TMP/cri" add .claude .gitignore; git -C "$TMP/cri" commit -q -m docs
cr_out="$(cd "$TMP/cr" && MSG=x run_skill_env save commit)"
echo 'see $CLAUDE_DIR' > "$TMP/cr/.claude/work/current/handoff.md"
# guards: without the guard, git -C .claude add -A walks up and commits into the code repo, also
# where that repo tracks .claude/, whose line must stay apart from the not-a-repo one, must not
# pass a handoff the checks refuse, and must not claim a work/ the code repo ignores; one run per
# fixture state (safety: save/commit.sh NOT A REPO | contract: save/SKILL.md step 8)
check "commit: NOT A REPO; a .claude/ the code repo tracks says so after the handoff checks, nothing staged there; an ignored work/ is NOT A REPO" "NOT A REPO: $TT/ng/.claude; nothing committed|CODE REPO: $TT/cr/.claude is tracked by the code repo and is committed with the code; nothing committed by /save|VARIABLE: work/current/handoff.md:1:see \$CLAUDE_DIR|save: not committed (work/current/handoff.md names a shell variable; write the path the resolve line printed, then run this again)|docs||NOT A REPO: $TT/cri/.claude; nothing committed" \
    "$(cd "$TMP/ng" && MSG=x run_skill_env save commit)|$cr_out|$(cd "$TMP/cr" && MSG=x run_skill_env save commit | paste -sd'|')|$(git -C "$TMP/cr" log -1 --format=%s)|$(git -C "$TMP/cr" diff --cached --name-only)|$(cd "$TMP/cri" && MSG=x run_skill_env save commit)"
proj "$TMP/p2" 'PEOPLE=solo'
printf '# Plan: Thing\n' > "$TMP/p2/.claude/work/current/plan.md"; echo note > "$TMP/p2/.claude/notes.md"
out_lf="$(cd "$TMP/p2" && MSG="plan and notes" run_skill_env save commit)"
# guards: the save line or the Save: subject changes, and done/gate-scan.sh misses the save (contract: done/gate-scan.sh, done/SKILL.md)
check "commit solo: staged list, the save line naming HEAD, the subject, add -A takes all" "1|save: $(git -C "$TMP/p2/.claude" rev-parse --short HEAD)|Save: plan and notes|notes.md work/current/plan.md" "$(has '^A  work/current/plan.md$' "$out_lf")|$(grep '^save:' <<<"$out_lf")|$(git -C "$TMP/p2/.claude" log -1 --format=%s)|$(git -C "$TMP/p2/.claude" show --name-only --format= HEAD | sort | paste -sd' ')"
printf '# Plan: Thing\r\n' > "$TMP/p2/.claude/work/current/plan.md"; printf 'note\r\nmore\r\n' > "$TMP/p2/.claude/notes.md"
out="$(cd "$TMP/p2" && MSG="crlf" run_skill_env save commit)"
# guards: eol_report misses a line-ending flip, or flags an LF change, and a whole-file line-ending churn commits unnoticed (platform: CRLF churn)
check "commit: EOL ONLY and EOL CHANGED before the save line; none for an LF change" "0|1|1|save: $(git -C "$TMP/p2/.claude" rev-parse --short HEAD)" "$(has '^EOL' "$out_lf")|$(has '^EOL ONLY: work/current/plan.md$' "$out")|$(has '^EOL CHANGED: notes.md \(1 added, 0 deleted besides\)$' "$out")|$(tail -n1 <<<"$out")"
# The handoff is read as text by the next session, where a variable names nothing.
printf '# Next session\n\n**Start here:** Read `$WORK_CURRENT/plan.md`.\nsee ${CLAUDE_DIR}/work\nin $PROJECT_DIR\n' > "$TMP/p2/.claude/work/current/handoff.md"
out="$(cd "$TMP/p2" && MSG=var run_skill_env save commit)"
# guards: the variable regex misses either form or a variable other than WORK_* and CLAUDE_DIR, or
# the refusal stages anyway (bit)
check "commit: a handoff naming \$WORK_CURRENT, \${CLAUDE_DIR} or \$PROJECT_DIR is refused and stages nothing" "VARIABLE: work/current/handoff.md:3:**Start here:** Read \`\$WORK_CURRENT/plan.md\`.|VARIABLE: work/current/handoff.md:4:see \${CLAUDE_DIR}/work|VARIABLE: work/current/handoff.md:5:in \$PROJECT_DIR|save: not committed (work/current/handoff.md names a shell variable; write the path the resolve line printed, then run this again)|" "$(paste -sd'|' <<<"$out")|$(git -C "$TMP/p2/.claude" diff --cached --name-only)"
# A headless save with no plan must not leave a handoff holding nothing but /decide's questions.
printf '# Next session\n\n**Open questions:**\n- Rename it? Recommended: yes.\n' > "$TMP/p2/.claude/work/current/handoff.md"
out="$(cd "$TMP/p2" && MSG=questions run_skill_env save commit)"
staged="$(git -C "$TMP/p2/.claude" diff --cached --name-only)"
printf '# Next session\r\n\r\n**Where things stand:** no task.\r\n**Start here:** read `%s/.claude/work/current/plan.md`, then `/start`.\r\n**Open questions:**\r\n- Rename it?\r\n' "$TMP/p2" > "$TMP/p2/.claude/work/current/handoff.md"
# guards: the open-questions guard is dropped, stages anyway, or a $-anchored grep refuses a full CRLF handoff naming a real path (bit)
check "commit: open questions alone are refused, stage nothing; a full CRLF handoff commits" "save: not committed (work/current/handoff.md holds open questions but no **Where things stand:** and **Start here:**; write them as step 7 says, then run this again)||1" "$out|$staged|$(cd "$TMP/p2" && has '^save: [0-9a-f]{7,}$' "$(MSG=questions run_skill_env save commit)")"
printf '# Next session\r\n\r\n**Where things stand:** x.\r\n**Start here:** confirm with the owner,\r\nthen remove the fallback.\r\n' > "$TMP/p2/.claude/work/current/handoff.md"
out="$(cd "$TMP/p2" && MSG=gated run_skill_env save commit)"
staged="$(git -C "$TMP/p2/.claude" diff --cached --name-only)"
printf '# Next session\n\n**Where things stand:** x.\n**Start here:** ask the user the first open question.\n**Open questions:**\n- Confirm with the owner that the fallback can go?\n' > "$TMP/p2/.claude/work/current/handoff.md"
# guards: a Start here that waits on the owner commits, and the next session acts on the unasked question (bit)
check "commit: a Start here waiting on an answer is refused, stages nothing; an ask passes" "GATED: work/current/handoff.md:4: confirm with||1" "$(head -1 <<<"$out")|$staged|$(cd "$TMP/p2" && has '^save: [0-9a-f]{7,}$' "$(MSG=asked run_skill_env save commit)")"
sh_gate() { printf '**Start here:** %s
' "$1" > "$TMP/sh.md"; bash "$ROOT_DIR/skills/save/start-here.sh" "$TMP/sh.md" h | head -1; }
# guards: a Start here naming a command or /ask is refused as a gate, or one that
# waits on an ask passes (bit)
check "start-here: confirm with a command, /ask pass; then ask, waits on are GATED" "||GATED: h:1:  ask |GATED: h:1: waits on " "$(sh_gate 'confirm with `git status` that it is clean.')|$(sh_gate 'run /ask on the open points.')|$(sh_gate 'fix it, then ask the owner.')|$(sh_gate 'the fix waits on the owner.')"

# --- route.sh: each sweep line's destination and the text to write there
rin='Settled: a -> b\nDecision: d1 -> unanswered: r1\nDecision: d2 -> leave it open\nDecision: d3 -> use X\nAction: a1 -> record it, not an issue\nAction: a2 -> drop it: stale\nAction: a3 -> unanswered: r3\nAction: a4 -> record it as an issue\nTrap: t1 -> record it with /trap\nTrap: t2 -> retire it with /trap retire\nTrap: t3 -> unanswered: r4\n'
rt() { printf -- "$rin" | MODE="$1" bash "$ROOT_DIR/skills/save/route.sh" | paste -sd'|'; }
# guards: a sweep line routed to the wrong file or skill, or an unanswered one sent to /decide or /trap inside /done (contract: save/SKILL.md step 3 and done/SKILL.md gate read these lines)
check "route: save, done and light tables" "== route (mode=save)|fix in its file: a -> b|Skill decide, ask: d1; recommended: r1|plan open question: - d2|Skill decide, answered: d3; answer: use X|plan task: - [ ] a1|strike: a2 (drop it: stale)|plan task: - [ ] a3 (sweep, recommended: r3)|issue (step 5): a4|Skill trap: /trap t1|Skill trap: /trap retire t2|handoff open question: - t3 (recommended: r4)|Skill decide once, with every \"Skill decide\" line above##plan open question: - d1 (sweep, recommended: r1)|plan open question: - t3 (sweep, recommended: r4)##where things stand: a -> b|open item: - d1 (recommended: r1)|nothing: a2 (dropped)|open item: - t3 (recommended: r4)" "$(rt save)##$(rt done | grep -o 'plan open question: [^|]*sweep[^|]*' | paste -sd'|')##$(rt light | tr '|' '\n' | grep -E '^(where|nothing|open item: - (d1|t3))' | paste -sd'|')"
par_collect worktree_section issues_section shared_commit_section edit_section lite_section
summary
