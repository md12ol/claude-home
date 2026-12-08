#!/usr/bin/env bash
# shellcheck disable=SC2154 # out and rc are set by capture in test-lib.sh
# Tests for the /park scripts (resolve, stamp, move): what park adds after the shared resolve.sh,
# whose shapes sweep/tests.sh covers.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
# A fake HOME whose .claude/hooks are the hooks under test, so the scripts resolve through them and
# the real ~/.claude is never consulted.
FH="$TMP/home"; mkdir -p "$FH/.claude/hooks"; cp "$S"/*.sh "$FH/.claude/hooks/"
H=(HOME="$FH" CLAUDE_CONFIG_DIR=)
# The script's own inputs go in as prefix assignments, not capture's pairs, so env.sh's cache key
# stays one per fixture.
pc() { cd "$1" && capture park "$2" "${H[@]}"; }
mv1() { SLUG="$2" BLOCKED_LONG="${3:-PR #7 merged}" BLOCKED="${4:-PR #7}" pc "$1" move; }

none_section() {
proj "$TMP/none" 'PEOPLE=solo' 'TRACKER_CLI=none'
E="$TMP/none/.claude"; mkdir -p "$E/work/issues"
printf '# Plan: #4 Thing\n' > "$E/work/current/plan.md"; printf '# Next session\r\n\r\nbody\r\n' > "$E/work/current/handoff.md"
printf '# #4 Thing\r\nStatus: open | Created: 2026-10-01\r\n\r\n## Log\r\n- 2026-10-01: Created\r\n' > "$E/work/issues/4-thing.md"
git -C "$E" add -A; git -C "$E" commit -q -m "Save: the task"
mv1 "$TMP/none" beta 'the vendor ships C:\new\table 2.0.' 'vendor 2.0'
# guards: issue logging with TRACKER_CLI=none breaks, or its line is left out of the park commit (contract: park/SKILL.md step 3 LOGGED)
# guards: a blocker naming a Windows path reaches the handoff or the issue log through awk -v, which turns its backslashes into line breaks and tabs (contract: skills/task.sh and load/unpark.sh print the Blocked on paragraph)
check "move: TRACKER_CLI=none logs the issue, in the park commit" "1||11" "$(has '^LOGGED: work/issues/4-thing.md$' "$out")|$(git -C "$E" status --short)|$(grep -cF 'ships C:\new\table 2.0' "$E/work/parked/beta/handoff.md")$(grep -cF 'ships C:\new\table 2.0' "$E/work/issues/4-thing.md")"
}

# In the config repo the skill is called as `bash skills/park/move.sh`: a relative $0 must still
# find stamp.sh after the script changes into the docs directory. The same project then takes a
# refusing pre-commit hook.
rel_section() {
proj "$TMP/rel" 'PEOPLE=solo'; F="$TMP/rel/.claude"
mkdir -p "$TMP/rel/skills/save"; cp -r "$ROOT_DIR/skills/park" "$TMP/rel/skills/"
cp "$ROOT_DIR/skills/env-lib.sh" "$TMP/rel/skills/"; cp "$ROOT_DIR/skills/save/planlib.sh" "$TMP/rel/skills/save/"
printf '# Plan: rel\n' > "$F/work/current/plan.md"; printf '# H\n' > "$F/work/current/handoff.md"
git -C "$F" add -A; git -C "$F" commit -q -m "rel, committed by hand"
out="$(cd "$TMP/rel" && env "${H[@]}" SLUG=rel BLOCKED_LONG='the fix lands.' BLOCKED=fix bash skills/park/move.sh 2>&1)"
# guards: $0 resolved after the cd into the docs dir, so stamp.sh is not found (bit); or a
# clean docs tree with no save commit at HEAD (a save with nothing new commits nothing) loops on the
# save gate (contract: park/SKILL.md step 3)
check "move: called by a relative path on a clean tree, parked and stamped" "1|1" "$(has '^PARKED, committed$' "$out")|$(grep -c '^\*\*Blocked on:\*\* the fix lands\.' "$F/work/parked/rel/handoff.md")"
printf '# Plan: h\n' > "$F/work/current/plan.md"; printf '# H\n' > "$F/work/current/handoff.md"
printf 'x\n' > "$F/unrelated.md"; git -C "$F" add -A; git -C "$F" commit -q -m "Save: h"
printf 'y\n' >> "$F/unrelated.md"; git -C "$F" add unrelated.md
mkdir -p "$F/.git/hooks"; printf '#!/bin/sh\necho refused by hook >&2\nexit 1\n' > "$F/.git/hooks/pre-commit"; chmod +x "$F/.git/hooks/pre-commit"
mv1 "$TMP/rel" hooked
# guards: a refused commit (a hook, a lock) is swallowed and the park reported as committed (bit)
check "move: a refused commit says so, exit 1" "1|1" "$(has '^PARKED, not committed: refused by hook$' "$out")|$rc"
# guards: a refused park sweeps in or unstages the user's other staged work (platform: git commit without a pathspec commits the whole index)
check "move: the unrelated staged file stays staged" "M  unrelated.md" "$(git -C "$F" status --short -- unrelated.md)"
}

# --- resolve.sh: after the docs line, what step 1 checks, so step 1 reads nothing by hand
proj "$TMP/solo" 'PEOPLE=solo' 'TRACKER_CLI=none'
par none_section; par rel_section
SD="$TMP/solo/.claude"
pc "$TMP/solo" resolve
# guards: NO PLAN or the blocker line dropped or moved off lines 2-3 (contract: park/SKILL.md step 0)
check "resolve: NO PLAN, then no blocker given" "NO PLAN: work/current/plan.md|blocker: none given" "$(sed -n 2,3p <<<"$out" | paste -sd'|')"
printf '# Plan: #3 Do the thing\n' > "$SD/work/current/plan.md"
pc "$TMP/solo" resolve
# guards: plan_slug or the free-name check breaks, so step 1 proposes a wrong or taken slug (contract: park/SKILL.md step 1)
# guards: a named slug load/unpark.sh refuses is offered as free, and the task parked under it can never come back (bit)
check "resolve: the heading, the slug, free; a named slug unpark.sh refuses is BAD SLUG" "plan: # Plan: #3 Do the thing|slug=do-the-thing from=heading|free: work/parked/do-the-thing|slug=PR 7 from=argument|BAD SLUG: 'PR 7'; a slug is letters, digits, dots, underscores and dashes, opening with a letter or digit, or /load cannot unpark it" "$(sed -n 2,4p <<<"$out" | paste -sd'|')|$(SLUG='PR 7' pc "$TMP/solo" resolve; sed -n 3,4p <<<"$out" | paste -sd'|')"
mkdir -p "$SD/work/parked/do-the-thing" "$SD/work/parked/do-the-thing-2"
printf '# Plan: Older thing\n' > "$SD/work/parked/do-the-thing/plan.md"
printf '# H\n**Blocked on:** PR #9 merged. Resume with `/load do-the-thing`.\n' > "$SD/work/parked/do-the-thing/handoff.md"
pc "$TMP/solo" resolve
# guards: the taken listing or the next-free loop breaks, so a park lands on an existing task's name (contract: park/SKILL.md step 1 TAKEN)
check "resolve: TAKEN, its heading and blocker, then the first free name" "TAKEN: work/parked/do-the-thing|  # Plan: Older thing|  **Blocked on:** PR #9 merged. Resume with \`/load do-the-thing\`.|free: work/parked/do-the-thing-3" "$(sed -n 4,7p <<<"$out" | paste -sd'|')"
rm -r "$SD/work/parked/do-the-thing" "$SD/work/parked/do-the-thing-2" "$SD/work/current/plan.md"
# guards: BLOCKED_LINE unread or untrimmed, so step 1 decides on a blocker it inferred (contract: park/SKILL.md step 0 BLOCKED_LINE)
# guards: the vague or event patterns change, so a non-event parks a task nobody can resume, or a real event is refused (bit)
# One case per branch: an event, the vague regex (upper case, a punctuation tail), the phrase regex alone, an event that saves a vague phrase.
bl="" nae=""
for b in '  PR #7 merged ' 'Later.' 'no rush really' 'it can wait until the vendor ships 2.0'; do
    BLOCKED_LINE="$b" pc "$TMP/solo" resolve
    [[ -n "$bl" ]] || bl="$(grep '^blocker:' <<<"$out")"
    nae+="$(has "^NOT AN EVENT: '$b' names nothing" "$out")"
done
check "resolve: the blocker from BLOCKED_LINE, trimmed; NOT AN EVENT for vague blockers only" "blocker: PR #7 merged|0110" "$bl|$nae"

# --- stamp.sh
D="$TMP/solo/.claude"
pc "$TMP/solo" stamp
# guards: the path loses tool_path and reads /tmp/..., which the Write tool cannot open (bit)
check "stamp: NO HANDOFF at a path the Write tool opens" "NO HANDOFF: $TT/solo/.claude/work/current/handoff.md" "$out"
printf '# Handoff\n\n**Machine:** box - saved 2026-10-19 10:00 - abc1234\nBlocked on: the vendor ships 2.0\nand answers ticket 41. Resume with `/load old`.\n\nsaved again: a saved word in the body stays.\n' > "$D/work/current/handoff.md"
ino="$(ls -i "$D/work/current/handoff.md")"
SLUG=tidy BLOCKED='PR #7 merged' pc "$TMP/solo" stamp
SLUG=tidy BLOCKED='PR #8 merged.' pc "$TMP/solo" stamp
# guards: the stamp lands off the Machine line, is duplicated by a second stamp, leaves an earlier plain or wrapped paragraph for task.sh to join to the new one, rewrites a saved in the body, keeps the save's time, or moves a temp file over the handoff, which takes that file's owner-only mode and turns a symlinked handoff into a copy (contract: skills/load/machine.sh reads Machine, skills/task.sh reads Blocked on; bit)
check "stamp: twice, one Blocked on under the Machine line parked now, the body intact" "# Handoff

**Machine:** box - parked $(date +%Y-%m-%d) T - abc1234
**Blocked on:** PR #8 merged. Resume with \`/load tidy\`.

saved again: a saved word in the body stays.
$ino" "$(sed -E 's/(parked [0-9-]+) [0-9]{2}:[0-9]{2} /\1 T /' "$D/work/current/handoff.md"; ls -i "$D/work/current/handoff.md")"
printf '# Handoff\r\n\r\n**Where:** x\r\n' > "$D/work/current/handoff.md"
SLUG=tidy BLOCKED='a thing' pc "$TMP/solo" stamp
# guards: the edit goes through sed -i or LF output and turns a CRLF handoff to LF (platform: sed -i and an LF rewrite turn a CRLF file LF)
check "stamp: keeps CRLF, line under the heading" "4 4 2" "$(wc -l < "$D/work/current/handoff.md" | tr -d ' ') $(tr -cd '\r' < "$D/work/current/handoff.md" | wc -c | tr -d ' ') $(grep -n '^\*\*Blocked on' "$D/work/current/handoff.md" | cut -d: -f1)"

# --- move.sh
printf '# Plan: #3 Thing\n- [ ] a\n' > "$D/work/current/plan.md"; printf '# Handoff\n\nbody\n' > "$D/work/current/handoff.md"
printf '# Decisions\n' > "$D/work/decisions.md"
git -C "$D" add -A; git -C "$D" commit -q -m "a live task"
printf 'unsaved\n' > "$D/work/scratch.md"
mv1 "$TMP/solo" alpha
# guards: the save gate loosens and a task is parked with no save, or the STOP moves or stamps first (bit)
check "move: STOP when HEAD is no save commit, nothing moved or stamped" "1|handoff.md plan.md|0" "$(has '^STOP: no /save commit since [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}; run Skill save first$' "$out")|$(ls "$D/work/current" | paste -sd' ')|$(grep -c 'Blocked on' "$D/work/current/handoff.md")"
GIT_COMMITTER_DATE="$(date -d '-31 minutes' '+%Y-%m-%dT%H:%M:%S')" git -C "$D" commit -q --allow-empty -m "Save: an old save"
mv1 "$TMP/solo" alpha
# guards: the age half of the save gate goes, so an old save passes for this session's (bit)
check "move: STOP when the save commit is over 30 minutes old" 1 "$(has '^STOP: no /save commit since ' "$out")"
rm "$D/work/scratch.md"
git -C "$D" commit -q --allow-empty -m "Save: just now"
mkdir -p "$D/work/parked/alpha"
mv1 "$TMP/solo" alpha
# guards: mv into an existing parked task, mixing two tasks' files (safety)
check "move: TAKEN when the parked directory exists, naming the free one" "TAKEN: work/parked/alpha exists; free: work/parked/alpha-2; nothing moved" "$out"
rmdir "$D/work/parked/alpha"
printf 'edited, not committed\n' >> "$D/work/decisions.md"
printf '# superseded\n' > "$D/work/current/plan_superseded.md"; printf 'x\n' > "$D/work/current/.notes"
git -C "$D" remote add origin "$TMP/no-such-origin.git"
mv1 "$TMP/solo" alpha
# guards: move.sh's output order or verdict changes under step 3's reading (contract: park/SKILL.md step 3), and a MACHINES=single park pushed unasked (bit)
check "move: the stamp line, the issue line, then committed, no push with MACHINES=single" "**Blocked on:** PR #7 merged. Resume with \`/load alpha\`.
NO ISSUE FILE: the plan heading names no #<n> with a work/issues/<n>-*.md
PARKED, committed
not pushed: MACHINES=single" "$out"
git -C "$D" remote remove origin
# guards: dotglob dropped, so dotfiles stay behind in current, or the stamp misses the moved handoff (safety)
check "move: every file moved, dotfiles and untracked ones too, current empty, the stamp kept" ".notes handoff.md plan.md plan_superseded.md||1" "$(ls -A "$D/work/parked/alpha" | paste -sd' ')|$(ls -A "$D/work/current")|$(grep -c '^\*\*Blocked on:\*\* PR #7 merged\. Resume with `/load alpha`\.$' "$D/work/parked/alpha/handoff.md")"
# guards: a commit without a pathspec sweeps the user's decisions.md edit into the park commit (platform: git commit without a pathspec commits the whole index)
check "move: only the moved paths committed" " M work/decisions.md" "$(git -C "$D" status --short)"
R="$TMP/root"; mkdir -p "$R/.claude/work"
printf 'SUB_REPOS="RepoA RepoB"\nWORK_PER_REPO=yes\n' > "$R/.claude/project.conf"
mv1 "$R" x
# guards: the WORK_CURRENT guard goes and "$WORK_CURRENT"/* expands at the per-repo root, moving the root's own files (safety)
check "move: STOP at a per-repo root" "STOP: no task directory here; run step 0 and do what it says" "$out"
repo "$R/RepoA" >/dev/null; mkdir -p "$R/.claude/work/RepoA/current"
printf '# Plan: a\n' > "$R/.claude/work/RepoA/current/plan.md"; printf '# H\n' > "$R/.claude/work/RepoA/current/handoff.md"
mv1 "$R/RepoA" 'PR 7'; bad="$out|$rc"
mv1 "$R/RepoA" pa
# guards: stamp.sh started from inside .claude/, where a per-repo project names no repo, so no project of that shape can park (bit)
# guards: a slug load/unpark.sh refuses is parked, and the task can never come back (bit)
check "move: a per-repo sub-repo parks, stamped; a slug unpark.sh refuses is BAD SLUG, exit 1, nothing moved" "BAD SLUG: 'PR 7'; a slug is letters, digits, dots, underscores and dashes, opening with a letter or digit, or /load cannot unpark it; nothing moved|1|**Blocked on:** PR #7 merged. Resume with \`/load pa\`.|PARKED, not a repo: nothing committed|handoff.md plan.md" "$bad|$(sed -n '1p;$p' <<<"$out" | paste -sd'|')|$(ls "$R/.claude/work/RepoA/parked/pa" | paste -sd' ')"

par_collect none_section rel_section
summary
