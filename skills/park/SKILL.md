---
name: park
description: "Sets a blocked task aside: a full save, a stamp naming the blocker, the move to parked/, a commit. Use when a task cannot proceed."
model: sonnet
---

# Park

A parked task comes back with `/load <slug>`. Park unfinished work that cannot proceed; finished
work is `/done`.

## 0. Resolve

```bash
SLUG='<the slug the user named, or empty>' BLOCKED_LINE='<the blocker as the user gave it, in their words, or empty>' bash "${CLAUDE_SKILL_DIR}/resolve.sh"
```

`BLOCKED_LINE` is what the user said blocks the task, copied, never one you worked out; empty when
they named none. Here and in step 3, write an embedded `'` as `'\''`, as `/trap` step 3 does:
inside single quotes a bare `'` ends the value. Run it from the project, never from inside `.claude/`. A `STOP` or `NO ENV`
line is reported as printed. Otherwise its lines are everything step 1 checks: read no file and
run no command by hand for it. Never read or write another owner's `work/<owner>/`.

## 1. Check

- `NO PLAN`: nothing to park. Stop.
- `blocker: none given`, a `NOT AN EVENT` line, or a blocker that names no event that would unblock
  it ("nothing in particular", "it can wait", "later"): it is deprioritised, not blocked. Park
  nothing: no `Skill save`, no `move.sh`. Ask for the event that would unblock it, and offer `/done`
  with an honest outcome instead (and, where the project's addendum names one, its deferred list,
  such as `work/deferred.md`); the turn ends on that question. Name the slug it would be parked
  under (the one given, else the `slug=` line's) in that question, for example "What event would
  unblock `<slug>`, or should `/done` close it instead?". Never invent a blocker, from the plan's
  open items or anywhere else, and never park on the instruction to park alone.
- No slug given: the `slug=` line's slug is the default; take it and name it in the report.
- `BAD SLUG`: `/load` could never unpark a task under that name (a slug opens with a letter or
  digit, then only letters, digits, `.`, `_` and `-`). Park nothing and end on the question "Park it as `<the slug made of letters, digits and dashes>`, or under another slug?".
- `TAKEN` (from step 0, or step 3's `move.sh`): take the `free:` name and say so, quoting the
  parked task's heading and `**Blocked on:**` line. If the user named the slug, park nothing yet
  and end on the question "Park it as `<free name>` instead, or under another slug?".
- Never merge two tasks into one directory.
- Uncommitted code (under the code checkout's `==` header, any line but `?? .claude/`): ask
  whether to commit it to the task branch, and park nothing until the user answers. Never switch,
  stash or reset the code branch.

## 2. Save

Run `/save` through the Skill tool (`Skill save`), in full, before anything is stamped or moved:
its own `Skill sweep` and the questions it asks included (anything half-decided is about to sit
untouched for days), through to its `save: <commit id>` line. Step 3 refuses to move without that
commit. Tell the save the task is being parked: its issue log line says what was done, not that
the task is parked; `move.sh` writes the one `Parked:` line.

## 3. Stamp, move and commit

Name the event that unblocks it, not a person or a feeling: "PR #7 merged", not "waiting on
review". `BLOCKED_LONG` is that event, one line the session brief prints beside the slug; `BLOCKED`
is its short form, for the commit message `Park <slug>: blocked on <short form>`.

```bash
SLUG='<slug>' BLOCKED_LONG='<the event that unblocks it>' BLOCKED='<short form>' bash "${CLAUDE_SKILL_DIR}/move.sh"
```

It prints the `**Blocked on:** <event>. Resume with \`/load <slug>\`.` line it wrote into the
handoff, with `TRACKER_CLI=none` a `LOGGED: <issue file>` or `NO ISSUE FILE: ...` line, and then
`PARKED, committed` (or `PARKED, not a repo: nothing committed`). It also turns the handoff's
`**Machine:**` line to `parked <now>`: the stamp's date and time are the script's, so never type
one into the handoff. After `PARKED, committed`, with `MACHINES=multi`, it pushes the docs repo from its
main branch only, printing `pushed` or `not pushed: <why>` (`MACHINES=single` and `on <branch>, not
<main>` included): report the line as
printed, so another machine's state is known. Never edit a parked plan afterwards. `PARKED, not committed: <why>` means the files moved but the commit failed
(a hook, a lock): report the line and leave the commit to the user. `MOVE FAILED: ...` means the
move itself failed after the stamp: report it as printed.

`STOP: no /save commit since <time>; run Skill save first`: the docs tree has uncommitted changes
and step 2 did not run or did not commit them. Run `Skill save`, then this block again. A save
that had nothing new to commit leaves a clean tree, which passes. `TAKEN: <dir> exists; free:
<dir>-<n>` or `BAD SLUG: ...`: nothing moved; go back to step 1's slug question, with that free
name. `STAMP FAILED: ...`: nothing moved; report it as printed. Any other `STOP` is reported as printed.

## 4. Report

Say briefly what was parked under which slug, what blocks it (quoted from the stamp), what else is
parked, and that `/start` is free while `/load <slug>` brings this one back. Do not start the next
task as part of `/park`.
