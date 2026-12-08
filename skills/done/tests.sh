#!/usr/bin/env bash
# Tests for the /done scripts beside this file: run through skills/test.sh, or alone from any dir.
# shellcheck disable=SC2154  # rc is set by test-lib.sh's capture
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
# shellcheck source=../save/planlib.sh
. "$ROOT_DIR/skills/save/planlib.sh"

# A fake HOME with a copy of the hooks, so the scripts' ~/.claude/hooks/env.sh lookup needs no install.
export HOME="$TMP/home"
mkdir -p "$HOME/.claude" && cp -r "$S" "$HOME/.claude/hooks"
P="$TMP/p"; D="$P/.claude"; CUR="$D/work/current"
# section <header prefix>...: the `== ` sections of $out whose header opens with each prefix, header
# included, all their lines joined by |
section() {
    local h
    for h; do awk -v h="$h" 'index($0, h) == 1 { p = 1; print; next } /^== / { p = 0 } p' <<<"$out"; done | paste -sd'|'
}
# slug_of <plan text>: plan_slug of a plan.md holding the text
slug_of() { printf '%s' "$1" > "$TMP/slug-plan.md" && plan_slug "$TMP/slug-plan.md"; }

# --- resolve.sh
proj "$P" 'PEOPLE=solo' 'TRACKER_CLI=gh' 'TRACKER_REPO=acme/proj' 'MERGE=pr'
echo .claude > "$P/.git/info/exclude"    # the docs repo is not the code repo's business
cd "$P" || exit 1
capture done resolve
# guards: the shim drops the slug or branch line after docs= (contract: done/SKILL.md step 0 reads all three)
check "resolve: the docs line, then the slug and branch lines" "docs=|NO PLAN: $TT/p/.claude/work/current/plan.md|branch=none in plan main=main|checkout: $TT/p (main)" "$(sed '1s/=.*/=/' <<<"$out" | paste -sd'|')"
proj "$TMP/sub" 'SUB_REPOS="RepoA RepoB"' 'WORK_PER_REPO=yes'

# --- merge.sh and delete-merged.sh, on a project of their own
merge_section() {
P="$TMP/pm"; D="$P/.claude"; CUR="$D/work/current"
proj "$P" 'PEOPLE=solo'
echo .claude > "$P/.git/info/exclude"
echo 'x = 1' > "$P/src.py"; git -C "$P" add -A; git -C "$P" commit -q -m src
cd "$P" || return
git -C "$P" switch -q -c 200-feature && echo f > "$P/f.txt" && git -C "$P" add -A && git -C "$P" commit -q -m "feature" && git -C "$P" switch -q main
echo dirty >> "$P/src.py"
B=200-feature MAIN=main capture done merge
# guards: merge.sh merges over uncommitted code, or the session goes on after STOP (bit | safety)
check "merge: STOP on uncommitted code, the code and the branch untouched" "STOP: uncommitted code| M src.py|Ask whether to commit it to 200-feature, stash it, or stop, and end the turn there: archive nothing, commit nothing, never stash or reset it yourself.| M src.py|" "$(paste -sd'|' <<<"$out")|$(git -C "$P" status --short --untracked-files=no)|$(git -C "$P" branch --merged main | grep 200-feature)"
git -C "$P" checkout -q -- src.py
B=200-feature MAIN=main capture done delete-merged
# guards: -d becomes -D or the --merged test is lost, deleting unmerged work (safety)
check "delete-merged: NOT MERGED, branch kept" "NOT MERGED: 200-feature waits on its PR; left alone (a squash or rebase merge also reads as unmerged here: check the PR's state)|200-feature" "$out|$(git -C "$P" branch --list 200-feature | tr -d ' *')"
feat="$(git -C "$P" rev-parse 200-feature)"
B=200-feature MAIN=main capture done merge
# guards: the merge or the delete after it breaks (contract: done/SKILL.md step 5)
check "merge: a merge commit on main holding the branch, still on main, branch deleted" "Merge branch 200-feature|yes|main|1|" "$(git -C "$P" log -1 --format=%s main | tr -d "'")|$(git -C "$P" merge-base --is-ancestor "$feat" main && echo yes)|$(git -C "$P" branch --show-current)|$(has '^Deleted branch 200-feature' "$out")|$(git -C "$P" branch --list 200-feature)"
git -C "$P" switch -q -c 201-conflict && echo theirs > "$P/f.txt" && git -C "$P" commit -q -am "theirs" && git -C "$P" switch -q main
echo ours > "$P/f.txt" && git -C "$P" commit -q -am "ours"
B=201-conflict MAIN=main capture done merge
# guards: the delete runs after a failed merge and the branch's work is lost (safety)
check "merge: a conflict keeps the branch" "201-conflict" "$(git -C "$P" branch --list 201-conflict | tr -d ' *')"
echo resolved > "$P/f.txt"; git -C "$P" add f.txt; git -C "$P" commit -q --no-edit
git -C "$P" switch -q -c 202-pr && echo pr > "$P/pr.txt" && git -C "$P" add -A && git -C "$P" commit -q -m "pr" && git -C "$P" switch -q main
git -C "$P" merge -q --no-ff --no-edit 202-pr
B=202-pr MAIN=main capture done delete-merged
del="$out"; B=202-pr MAIN=main capture done merge
# guards: a merged PR branch is left behind (contract: done/SKILL.md step 5, delete-merged.sh); or merge.sh on a branch already
# gone fails with git's error, which step 5 cannot archive past (contract: done/SKILL.md step 5 SKIPPED)
check "delete-merged: deletes the merged branch; merge.sh then skips it" "1||SKIPPED: no branch 202-pr here; nothing to merge" "$(has '^Deleted branch 202-pr' "$del")|$(git -C "$P" branch --list 202-pr)|$out"
# git cannot delete a branch a linked worktree has checked out: the merge happens, the branch stays.
git -C "$P" worktree add -q -b 203-wt "$TMP/wt203" 2>/dev/null
echo w > "$TMP/wt203/w.txt"; git -C "$TMP/wt203" add -A; git -C "$TMP/wt203" commit -q -m "wt work"
echo more >> "$TMP/wt203/w.txt"
B=203-wt MAIN=main capture done merge
stop="$(sed -n 1,3p <<<"$out" | paste -sd'|')"; git -C "$TMP/wt203" checkout -q -- w.txt
B=203-wt MAIN=main capture done merge
# guards: merge.sh calls branch -d on a worktree's branch and fails after the merge (bit);
# or merges the worktree's committed tip over its uncommitted work and archives the task (safety)
check "merge: a dirty worktree stops; then its branch merged, KEPT last, branch and worktree stay" "STOP: uncommitted code|-- $TMP/wt203| M w.txt|Merge branch 203-wt|KEPT: branch 203-wt is checked out in $TMP/wt203|0|203-wt|yes" "$stop|$(git -C "$P" log -1 --format=%s main | tr -d "'")|$(tail -n1 <<<"$out")|$(has '^Deleted branch' "$out")|$(git -C "$P" branch --list 203-wt | tr -d ' *+')|$([[ -d "$TMP/wt203" ]] && echo yes)"
git -C "$P" worktree remove --force "$TMP/wt203"; git -C "$P" branch -q -d 203-wt
git -C "$P" branch -q 204-up && git -C "$P" switch -q -c 204-own && echo o > "$P/o.txt" && git -C "$P" add -A && git -C "$P" commit -q -m own
git -C "$P" branch -q -u 204-up
B=204-own MAIN=main capture done merge
# guards: the checkout's own branch reported KEPT, or a merged branch left behind because its
# upstream lags (bit)
check "merge: the checkout's own branch, its upstream behind, merged and deleted, no KEPT" "1|0|" "$(has '^Deleted branch 204-own' "$out")|$(has '^KEPT' "$out")|$(git -C "$P" branch --list 204-own)"
}

# --- archive.sh, then commit.sh, on a project of their own
archive_section() {
P="$TMP/pa"; D="$P/.claude"; CUR="$D/work/current"
proj "$P" 'PEOPLE=solo'; mkdir -p "$D/work/issues"
cd "$P" || return
printf '# Plan: Gate\n' > "$CUR/plan.md"; printf 'h\n' > "$CUR/handoff.md"; printf 'x\n' > "$CUR/.hidden"; mkdir -p "$CUR/notes" && echo n > "$CUR/notes/a.md"
ym="$(date +%Y-%m)"; today="$(date +%Y-%m-%d)"
printf '# Decisions\n\n## Task complete: old-thing \342\200\224 2026-01-01\n' > "$D/work/decisions.md"
printf 'x\n' > "$D/work/archive"; dec0="$(cat "$D/work/decisions.md")"
SLUG=add-export capture done archive
# guards: the marker is written before a failed move, silently, and a rerun writes a second one beside a split archive (bit)
check "archive: a failed move is ARCHIVE FAILED, exit 1, no marker, nothing moved" "ARCHIVE FAILED: work/current to work/archive/${ym}_add-export; no marker written, no issue closed; check both|1|same|.hidden handoff.md notes plan.md" "$(grep -v '^mkdir: ' <<<"$out")|$rc|$([[ "$(cat "$D/work/decisions.md")" == "$dec0" ]] && echo same)|$(ls -A "$CUR" | paste -sd' ')"
rm "$D/work/archive"
SLUG=add-export capture done archive
# guards: the archive output lines change (contract: done/SKILL.md step 7)
check "archive: ARCHIVED, then MARKER and its body, then the issue line" "ARCHIVED to work/archive/${ym}_add-export
MARKER: ## Task complete: add-export - $today
MARKER BODY: Closed $today; archived to \`work/archive/${ym}_add-export/\`.
NO ISSUE FILE: the plan heading names no #<n> with a work/issues/<n>-*.md" "$out"
# guards: the non-ASCII separator sed or the EOL handling breaks the appended marker (platform: a cp1252 console mangles an em dash)
check "archive: blank line, the marker in the file's form with a dash for the em dash, its body" "|## Task complete: add-export - $today|Closed $today; archived to \`work/archive/${ym}_add-export/\`." "$(tail -n3 "$D/work/decisions.md" | paste -sd'|')"
# guards: dotglob is lost and dotfiles stay behind (bit)
check "archive: every file moved, dotfiles and dirs included" "|.hidden handoff.md notes plan.md" "$(ls -A "$CUR")|$(ls -A "$D/work/archive/${ym}_add-export" | paste -sd' ')"
printf 'again\n' > "$CUR/plan.md"
SLUG=add-export capture done archive
# guards: an existing archive is overwritten or merged into (safety | contract: done/SKILL.md steps 1 and 7)
check "archive: TAKEN, exit 1, nothing moved" "TAKEN: work/archive/${ym}_add-export exists; slug=add-export-2|1|plan.md" "$out|$rc|$(ls -A "$CUR")"
mkdir "$D/work/archive/${ym}_add-export-2"
SLUG=add-export capture done slug
# guards: step 1 misses an argument's taken archive, names another dir than archive.sh, or offers a taken -2 (bit | contract: done/SKILL.md step 1 archives under the slug= it prints)
check "slug: an argument whose archive directory exists, the next free -<n>" "slug=add-export from=argument|TAKEN: work/archive/${ym}_add-export exists; slug=add-export-3" "$(paste -sd'|' <<<"$out")"
rmdir "$D/work/archive/${ym}_add-export-2"
printf '# #5 Thing\r\nStatus: open | Created: 2026-10-01\r\n\r\n## Log\r\n- 2026-10-01: Created\r\n' > "$D/work/issues/5-thing.md"
printf '# Plan: #5 Thing\n' > "$CUR/plan.md"
SLUG=five capture done archive
# guards: issue_log drops the CR or the close (platform: a CRLF file read as text | contract: done/SKILL.md step 7)
check "archive: TRACKER_CLI=none closes the issue, its status and log in its CRLF" "1|Status: closed $today | Created: 2026-10-01|- $today: Archived to work/archive/${ym}_five|6" "$(has '^CLOSED: work/issues/5-thing.md$' "$out")|$(sed -n 2p "$D/work/issues/5-thing.md" | tr -d '\r')|$(tail -n1 "$D/work/issues/5-thing.md" | tr -d '\r')|$(tr -cd '\r' < "$D/work/issues/5-thing.md" | wc -c | tr -d ' ')"
# guards: the WORK_CURRENT guard goes and mv moves the root's entries from "$WORK_CURRENT"/* (safety)
check "archive: STOP at a per-repo root" "STOP: no task directory here; run step 0 and do what it says" "$(cd "$TMP/sub" && run_skill_env done archive SLUG=x)"
printf '# Decisions\r\n' > "$D/work/decisions.md"; printf 'again\n' > "$CUR/plan.md"
SLUG=crlf-case capture done archive
# guards: the eol detection breaks and a CRLF decisions.md gets LF lines (platform: a CRLF file read as text)
check "archive: a CRLF decisions.md keeps CRLF, the body line too" "4 1" "$(tr -cd '\r' < "$D/work/decisions.md" | wc -c | tr -d ' ') $(grep -c 'Task complete: crlf-case' "$D/work/decisions.md")"

# --- commit.sh
SLUG=add-export capture done commit
# guards: commit.sh stages or reports the wrong files, or commits under another message (contract: done/SKILL.md step 8)
check "commit: the staged list, the done line at HEAD, the message" "1|done: $(git -C "$D" rev-parse --short HEAD)|Done: add-export" "$(has "^A  work/archive/${ym}_add-export/plan.md$" "$out")|$(grep '^done:' <<<"$out")|$(git -C "$D" log -1 --format=%s)"
}
par merge_section; par archive_section

# --- plan_slug, which slug.sh prints at step 0
# One plan per line of the joined result, in this order:
# guards: the slug comes from the wrong task or keeps the <n>- prefix (contract: done/SKILL.md steps 0 and 1 archive under slug=)
# guards: the heading form keeps the #<n> or loses the objective (contract: done/SKILL.md step 0)
# guards: plan_branch stops reading "the", "a" or "a new" before branch, or the <owner>_ prefix stays (bit)
# guards: the widened branch regex reads a task that only mentions a branch (bit)
# guards: the CR or the non-ASCII heading separator breaks the slug (platform: a CRLF file read as text; a cp1252 console mangles an em dash)
# guards: plan_branch loses its ticked-task pattern (bit)
# guards: a branch named with underscores loses its first word as an owner prefix under a BRANCH_PATTERN that has none, and /done archives the task under the wrong words (contract: done/SKILL.md step 1 takes slug= unasked)
check "slug: first Create branch task <n>- stripped; heading #<n> dropped; ticked, unverified, numbered Create the/a/a new branch; a branch only mentioned; em dash and CRLF heading; a ticked task reworded to Branch" \
    "add-export from=branch|add-the-export-v2 from=heading|split-report-pages from=branch|new-thing from=branch|x-y from=branch|merge-only from=heading|em-dash-heading from=heading|gone from=branch|fix-typo from=branch" "$(
    { slug_of $'# Plan: Add the Export\n\n- [ ] Create branch `14-add-export`\n- [ ] Create branch `999-other`\n'
      slug_of $'# Plan: #12 Add the Export (v2)\n'
      slug_of $'# Plan: X\n\n- [x] Create the branch `Alice_Split_report_pages` in shared\n'
      slug_of $'# Plan: X\n\n- [~] Create a branch `7-new-thing`\n'
      slug_of $'# Plan: X\n\n1. [ ] Create a new branch `x-y`\n'
      slug_of $'# Plan: Merge Only\n\n- [ ] Merge the branch `other` into main\n- [ ] Delete a branch `old`\n'
      slug_of $'# Plan \342\200\224 Em Dash Heading\r\n'
      slug_of $'# Plan: Gone\n\n- [x] Branch `gone` created\n'
      BRANCH_PATTERN='<n>-<slug>' slug_of $'# Plan: X\n\n- [ ] Create branch `fix_typo`\n'; } | paste -sd'|')"

# --- branch.sh, in a throwaway code repo with a task branch
printf '# Plan: Add the Export\n\n- [x] Create branch `14-add-export`\n' > "$CUR/plan.md"
git -C "$P" switch -q -c 14-add-export && echo work > "$P/work.txt" && git -C "$P" add -A && git -C "$P" commit -q -m "task commit" && git -C "$P" switch -q main
capture done branch
# guards: branch.sh stops listing the unmerged commits (contract: done/SKILL.md step 0 picks the merge step from them)
# guards: /check runs on a checkout that does not hold the task branch, or branch.sh switches the user's checkout (bit | safety)
check "branch: the branch, main, the unmerged commit, and no checkout holds it" "branch=14-add-export main=main|unmerged commits:|<id> task commit|NO CHECKOUT: no checkout holds 14-add-export, so /check cannot run on it; check it out, then run /done again: git -C '$TT/p' switch 14-add-export|main" "$(sed -E 's/^[0-9a-f]{7,} /<id> /' <<<"$out" | paste -sd'|')|$(git -C "$P" branch --show-current)"
printf '# Plan: Add the Export\n' > "$CUR/plan.md"; git -C "$P" switch -q 14-add-export
capture done branch
# guards: a plan naming no branch loses the obvious default, or /check's checkout is not the one holding it (bit | contract: done/SKILL.md step 1 takes default:)
check "branch: none in plan, the one candidate as the default, its checkout" "branch=none in plan main=main|default: 14-add-export (checked out in the project; the only local branch with commits not in main)|unmerged commits:|<id> task commit|checkout: $TT/p (14-add-export)" "$(sed -E 's/^[0-9a-f]{7,} /<id> /' <<<"$out" | paste -sd'|')"
git -C "$P" switch -q -c 16-other main && echo o > "$P/other.txt" && git -C "$P" add -A && git -C "$P" commit -q -m other && git -C "$P" switch -q main
capture done branch
# guards: with two branches holding work, branch.sh picks one instead of leaving the choice to the user (contract: done/SKILL.md step 3 asks on candidates:)
check "branch: none in plan, two candidates, no default" "branch=none in plan main=main|candidates: 14-add-export 16-other|checkout: $TT/p (main)" "$(paste -sd'|' <<<"$out")"
git -C "$P" branch -q -D 16-other; printf '# Plan: Add the Export\n\n- [x] Create branch `14-add-export`\n' > "$CUR/plan.md"
git -C "$P" merge -q --no-ff --no-edit 14-add-export
capture done branch
# guards: main..branch is inverted or the header is lost (contract: done/SKILL.md step 0 "none listed: it is merged")
check "branch: merged, nothing listed under the header" "$(printf 'branch=14-add-export main=main\nunmerged commits:\ncheckout: %s/p (main)' "$TT")" "$out"

# --- gate-scan.sh, with the plan's open questions, where the sweep's unasked Decisions land inside /done
printf '# Plan: Gate\n\n- [x] Create branch `14-add-export`\n- [ ] Open item\n- [~] Unverified item (unverified since 2026-10-01)\n2. [ ] Numbered item\n- [x] Done item\n\n## Open questions\n- Which cache? (sweep) Options: disk, memory; recommended: disk\n1. Keep the flag?\n\n## Out of scope\n- Not a question\n' > "$CUR/plan.md"
mk='src.py:1:x = 1  # TEMPORARY (2026-10-01, #7) remove with the flag'
printf '%s\n' "${mk#src.py:1:}" > "$P/src.py"; git -C "$P" add -A; git -C "$P" commit -q -m "marker"
printf '# Issues to file\n\n`/done` lists anything still `Filed: not yet` before archiving.\n\n### <title>\n- Filed: not yet\n- Where:\n\n### Real finding\n- Filed: not yet\n- Where: src.py\n\n### Already filed\n- Filed: #9\n\n### Second real\nFiled: not yet\n\n### Bullet bold\n- **Filed:** not yet\n\n### Colon outside\n- **Filed**: not yet\n\n### Bold value\n- Filed: **not yet**\n\n### Bold filed\n- **Filed:** #12\n\n### Bold one\n**Filed:** not yet\n' > "$D/work/issues.md"
printf '# Hotfixes\n\n### <title>\n- When:\n\n### Patch the thing\n- When: 2026-10-02\n' > "$D/work/hotfixes.md"
capture done gate-scan
# guards: a section's parse or header changes: open items, markers, issues.md count and template skip, hotfixes (bit | contract: done/SKILL.md step 4 reads every == section)
# guards: the open-questions awk's section bounds change and a question is lost or Out of scope leaks in (contract: done/SKILL.md step 4)
# guards: the awk's h != "" guard is lost and the intro's Filed: not yet counts, or the Filed regex narrows and misses a bold or bulleted form (bit)
check "gate-scan: every section after the gate lines" "== plan: open items (work/current/plan.md)
4:- [ ] Open item
5:- [~] Unverified item (unverified since 2026-10-01)
6:2. [ ] Numbered item
== plan: open questions (work/current/plan.md)
10:- Which cache? (sweep) Options: disk, memory; recommended: disk
11:1. Keep the flag?
== TEMPORARY markers ($TT/p)
$mk
== TEMPORARY markers (branch 14-add-export)
(none)
== work/issues.md: 6 not yet filed
9: ### Real finding
16: ### Second real
19: ### Bullet bold
22: ### Colon outside
25: ### Bold value
31: ### Bold one
== work/hotfixes.md: entries
6:### Patch the thing
== work/collab.md: no file" "$(sed -n '/^== plan: open items/,$p' <<<"$out")"
printf '# Collab\n\n## Item one\n' > "$D/work/collab.md"
printf 'PEOPLE=solo\nTRACKER_CLI=none\nTRACKER_FIRST=yes\n' > "$D/project.conf"; env_forget
mkdir -p "$D/work/issues"; printf '# 1 open\nStatus: open\n' > "$D/work/issues/1-open.md"; printf '# 2 closed\nStatus: closed 2026-10-01\n' > "$D/work/issues/2-closed.md"
capture done gate-scan
# guards: the collab line or the open issue files with TRACKER_CLI=none disappear (contract: done/SKILL.md step 4)
check "gate-scan: collab.md and the open issue files" "== work/issues/: open files|work/issues/1-open.md|== work/collab.md: exists (2 headings); read it for items this task settled" "$(section '== work/issues/' '== work/collab.md')"
rm "$D/work/issues.md"; rm "$CUR/plan.md"
printf 'PEOPLE=solo\n' > "$D/project.conf"; env_forget

# --- gate-scan.sh: the gate's three opening lines, ready to copy
capture done gate-scan
mkdir -p "$TMP/nr/.claude/work/current"; echo 'PEOPLE=solo' > "$TMP/nr/.claude/project.conf"
repo "$TMP/cr" >/dev/null; mkdir -p "$TMP/cr/.claude/work/current"; echo 'PEOPLE=solo' > "$TMP/cr/.claude/project.conf"
git -C "$TMP/cr" add .claude; git -C "$TMP/cr" commit -q -m docs; echo note > "$TMP/cr/.claude/notes.md"
repo "$TMP/cri" >/dev/null; mkdir -p "$TMP/cri/.claude/work"; echo 'PEOPLE=solo' > "$TMP/cri/.claude/project.conf"; echo .claude/work/ > "$TMP/cri/.gitignore"
git -C "$TMP/cri" add .claude .gitignore; git -C "$TMP/cri" commit -q -m docs
# guards: the gate lines change form or get a fence, or the empty scan loses its markers (bit | contract: done/SKILL.md step 4 gate lines)
# guards: docs that are no git repo print save: none, which sends /done back to a save that cannot commit, so /done never passes (bit | contract: done/SKILL.md step 4)
# guards: docs the code repo tracks get the not-a-repo lines /done reports as a failure, and
# commit.sh's add walks up and commits into the code repo; one whose work/ the code repo ignores
# must stay NOT A REPO (safety | contract: done/SKILL.md steps 4 and 8)
check "gate lines: not run, numbered the same, no plan and no issues.md; docs that are no git repo get a save line of their own" "== gate lines: copy these three as plain text, never in a code fence, then one numbered list
save: none (the docs HEAD <id> init is no save commit; run step 2)
/check: not run
code-review: not run
== gate list: its items 1 and 2, copied as printed; failures and findings hang under them
1. /check: not run
2. code-review: not run
== plan: open items (work/current/plan.md)
(no plan.md)
== work/issues.md: no file
save: not a repo ($TT/nr/.claude is not a git repo, so a save commits nothing)
save: code repo ($TT/cr/.claude is tracked by the code repo, so a save commits nothing; the docs are committed with the code)
NOT A REPO: $TT/nr/.claude; nothing committed
CODE REPO: $TT/cr/.claude is tracked by the code repo and is committed with the code; nothing committed by /done
docs|
save: not a repo ($TT/cri/.claude is not a git repo, so a save commits nothing)
NOT A REPO: $TT/cri/.claude; nothing committed" "$(sed -n 1,9p <<<"$out" | sed -E 's/HEAD [0-9a-f]{7,} /HEAD <id> /'; grep '^== work/issues.md' <<<"$out"; cd "$TMP/nr" && run_skill_env done gate-scan | sed -n 2p
    cd "$TMP/cr" && run_skill_env done gate-scan | sed -n 2p; cd "$TMP/nr" && run_skill_env done commit SLUG=x
    cd "$TMP/cr" && run_skill_env done commit SLUG=x; echo "$(git -C "$TMP/cr" log -1 --format=%s)|$(git -C "$TMP/cr" diff --cached --name-only)"
    cd "$TMP/cri" && run_skill_env done gate-scan | sed -n 2p; cd "$TMP/cri" && run_skill_env done commit SLUG=x)"
git -C "$D" commit -q --allow-empty -m "Save: before the gate"
CHECK='== summary: 2 pass, 0 fail, 2 skip, 0 hits - reused from 2000-01-02 03:04 - logs in /tmp/x' REVIEW=3 capture done gate-scan
# guards: the CHECK parse keeps the logs tail or reformats the counts (bit)
# guards: a reused /check loses its stamp or carries it inside the counts (contract: done's gate line, from check/run.sh's summary)
check "gate lines: save, a reused /check with reused from outside the counts, code-review, then the list and the scan" "save: $(git -C "$D" rev-parse --short HEAD)|/check: run (2 pass, 0 fail, 2 skip, 0 hits), reused from 2000-01-02 03:04|code-review: run (3 findings)|== gate list: its items 1 and 2, copied as printed; failures and findings hang under them|1. /check: run (2 pass, 0 fail, 2 skip, 0 hits), reused from 2000-01-02 03:04|2. code-review: run (3 findings)|== plan: open items (work/current/plan.md)" "$(sed -n '2,8p' <<<"$out" | paste -sd'|')"

# --- gate-scan.sh with the plan branch in a linked worktree: its status and markers, labelled
printf '# Plan: Wt\n\n- [ ] Create branch `7-wt`\n' > "$CUR/plan.md"
git -C "$P" worktree add -q -b 7-wt "$TMP/wt7" 2>/dev/null
echo '// TEMPORARY (2026-10-02, #7) drop' > "$TMP/wt7/tmp.rs"; git -C "$TMP/wt7" add tmp.rs; echo more >> "$TMP/wt7/work.txt"
out="$(cd "$TMP/wt7" && run_skill_env done gate-scan)"
# guards: plan_worktree or the worktree branch of gate-scan.sh breaks, and the task's changes go unseen (contract: done/SKILL.md step 4)
check "gate-scan worktree: both checkouts' markers, the worktree's status" "== TEMPORARY markers ($TT/p)|$mk|== TEMPORARY markers ($TT/wt7, 7-wt)|$mk|tmp.rs:1:// TEMPORARY (2026-10-02, #7) drop|== plan branch worktree: $TT/wt7 (7-wt)|A  tmp.rs| M work.txt" "$(section '== TEMPORARY markers' '== plan branch worktree')"
git -C "$TMP/wt7" commit -q -m marker; git -C "$P" worktree remove --force "$TMP/wt7"
capture done gate-scan
# guards: a plan branch no checkout holds loses its markers (contract: done/SKILL.md step 4)
check "gate-scan: a plan branch no checkout holds, grepped as a tree" "== TEMPORARY markers (branch 7-wt)|7-wt:$mk|7-wt:tmp.rs:1:// TEMPORARY (2026-10-02, #7) drop" "$(section '== TEMPORARY markers (branch')"
git -C "$P" branch -q -D 7-wt; rm "$CUR/plan.md"

# --- recheck.sh: after a fix commit, /check reruns only when code changed since the checked commit
printf '# Plan: Fix\n\n- [x] Create branch `9-fix`\n' > "$CUR/plan.md"
git -C "$P" branch -q 9-fix main
since="$(git -C "$P" rev-parse --short 9-fix)"
CL='/check: run (5 pass, 0 fail, 0 skip, 0 hits)'
SINCE="$since" CHECK="$CL" capture done recheck
# guards: an unchanged branch reruns /check or loses its line (contract: done/SKILL.md step 4, recheck.sh)
check "recheck: no commit since, the /check line as it was" "recheck: no (no change since $since)|$CL" "$(paste -sd'|' <<<"$out")"
git -C "$P" switch -q 9-fix; mkdir -p "$P/docs"; echo n > "$P/docs/notes.md"; echo r > "$P/README.md"; git -C "$P" add -A; git -C "$P" commit -q -m "docs fix"; git -C "$P" switch -q main
printf '# Plan: Fix\n' > "$CUR/plan.md"
SINCE="$since" B=9-fix CHECK="$CL" capture done recheck
# guards: the .claude/ or .md filter changes and a docs fix reruns /check (bit | contract: done/SKILL.md step 4, recheck.sh)
# guards: B, the task branch /done passes, is ignored and main's HEAD compared when the plan names none (contract: done/SKILL.md step 4, recheck.sh's B)
check "recheck: a docs-only fix keeps the earlier /check" "recheck: no (docs only: 2 files since $since)|$CL (unchanged by the fix: docs only)" "$(paste -sd'|' <<<"$out")"
git -C "$P" switch -q 9-fix; git -C "$P" mv src.py src.md; mkdir -p "$P/skills/x"; echo s > "$P/skills/x/SKILL.md"; git -C "$P" add skills; git -C "$P" commit -q -m "code fix"; git -C "$P" switch -q main
SINCE="$since" B=9-fix CHECK="$CL" capture done recheck
# guards: a code change, here renamed to Markdown on the plan branch while main is checked out, or
# a SKILL.md, which is instructions, skips the rerun (contract: done/SKILL.md step 4, recheck.sh)
check "recheck: code renamed to Markdown, and a SKILL.md, on the plan branch rerun" "recheck: yes (2 files outside .claude/ not Markdown: skills/x/SKILL.md src.py)" "$out"
git -C "$P" branch -q -D 9-fix; rm "$CUR/plan.md"

proj "$TMP/sh2" 'PEOPLE=shared'
printf 'test@example.com alice Alice\nbob@example.com bob Bob\n' > "$TMP/sh2/.claude/work/owners.txt"
mkdir -p "$TMP/sh2/.claude/work/alice/current" "$TMP/sh2/.claude/work/bob/current" "$TMP/sh2/.claude/work/archive/2026-01_x" "$TMP/sh2/.claude/work/issues"
echo a > "$TMP/sh2/.claude/work/alice/current/plan.md"; echo b > "$TMP/sh2/.claude/work/bob/current/plan.md"
echo r > "$TMP/sh2/.claude/work/archive/2026-01_x/README.md"; echo i > "$TMP/sh2/.claude/work/issues/1-x.md"; echo stray > "$TMP/sh2/.claude/stray.md"
git -C "$TMP/sh2/.claude" add work/bob/current/plan.md
out="$(cd "$TMP/sh2" && run_skill_env done commit SLUG=x)"
# guards: one add with every pathspec stages nothing, or another owner's files, staged beforehand or not, are committed (bit | safety)
check "commit shared: archive, owner, issues and work/*.md only" "1|work/alice/current/plan.md work/archive/2026-01_x/README.md work/issues/1-x.md|1|1" "$(has '^done: [0-9a-f]{7,}$' "$out")|$(git -C "$TMP/sh2/.claude" show --name-only --format= HEAD | sort | paste -sd' ')|$(has '^A  work/bob/current/plan.md$' "$out")|$(has '^\?\? work/owners.txt$' "$out")"

par_collect merge_section archive_section
summary
