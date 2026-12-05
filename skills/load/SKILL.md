---
name: load
description: "Resumes the current task, or a parked one by slug: reads the handoff, plan and traps and reports where things stand. Use at session start."
model: sonnet
---

# Load

`/load` is read-only except when it unparks a task (and parks the one in its way), the docs pull
with `MACHINES=multi`, and the dump of its full output it overwrites in the temp folder, one file
per project. It never runs
`/check`, ticks a marker or edits a doc: it reports where the docs are wrong, and `/save` or the
user fixes them. It never reads or writes another owner's `work/<owner>/`.

## 0. Resolve

```bash
bash "${CLAUDE_SKILL_DIR}/resolve.sh"
```

Run it first, from where the session is: never after a `cd`, never from inside `.claude/`. A `STOP`
or `NO ENV` line is reported with its next line and ends the turn. A `LITE: file=<path>` line means no project setup serves
this folder: under `== .claude-handoff.md` it printed `modified: <date>` and the file, or `nothing
saved here`. Report from it (Where things stand, Start here, Open items, that date), or say there is nothing saved
here, run no other step, change nothing and wait for the user. `IGNORED: <file>: ...` under a docs
line: mention it once in the report. Otherwise its `docs=`, `project=`, `current=`, `parked=`
and `repo=` values are `<docs>`, `<project>`, `<current>`, `<parked>` and `<repo>` below.

## 1. Choose the task

Under `== task` it printed one line per finding, or `(none)`: `CURRENT: <plan heading>`,
`LEFTOVERS: <files>`, `PARKED <slug>: <blocker>` and `NO WORK DIR: <dir>: <which case>`.

- Slug given: use `<parked>/<slug>/`. If no `PARKED` line names it, list the parked slugs and stop;
  never guess a near match. A `CURRENT` or `LEFTOVERS` line comes first, by its rule below, before
  anything is unparked.
- No slug, `CURRENT`: use the current task. Name the parked ones and their blockers in the report.
- No slug, no `CURRENT`, one task parked: unpark it and say so.
- No slug, no `CURRENT`, several parked: ask, listing each slug with its blocker; unpark none.
- `(none)`: there is no task. Still run step 2 with an empty slug: report its traps, open issues,
  markers and status as for a task, then suggest `/start`.
- `LEFTOVERS`: files in `<current>` with no plan. List them and ask; unpark nothing into them until
  the user answers. A `handoff.md` among them is the last session's note: report its `Start here`.
  When the user says to unpark anyway, step 2 runs with `LEFTOVERS='park'`: the files move to
  `<parked>/leftovers-<date>/`, which later loads list as a parked task.
- `NO WORK DIR`: the line ends with which case it is (nobody has started a task here yet, this
  owner has started none, or an incomplete install). Quote that case in the report.

A task unparks whether or not its blocker has happened. To unpark while `CURRENT` is printed,
`/park` that task first and name both tasks in the report: a session that thinks it parked nothing
will `/save` over the wrong plan.

## 2. Read

```bash
SLUG='<slug>' LEFTOVERS='<park or empty>' bash "${CLAUDE_SKILL_DIR}/read.sh"
```

`<slug>` is the task step 1 unparks, else empty. `LEFTOVERS` is `park` only when the user said to
move the leftovers aside, else empty. Run it once and read all of it: never pipe it
through `head` or `tail`, and when the tool saves a long output to a file, Read that file to its
last line. The plan comes without its `[x]` and struck items, and decisions.md and traps.md as
their last 40 lines; the `full: <path>` line names a file holding the output uncapped: Read it when
something you need was cut.

A `STOP:` or `UNPARK FAILED:` line is reported with its next line and ends the turn: never merge,
rebase, reset or reconcile. `UNPARK FAILED:` names the step that failed and whether the task was
rolled back to parked; when the rollback did not finish, say so first. A `pull: failed (...)` line
is reported, not fixed: never merge, rebase or reset after it either. Report the `pull:`,
`pushed`, `not pushed:`, `was blocked on:`, `branches:` and `pull requests:` lines as printed; the
unpark's push is its own, whatever `PUSH_WARN` says, and is made from the docs repo's main branch
only: `not pushed: on <branch>, not <main>` means the unpark commit sits on that branch, which no
other machine reads. Then act on the sections:

- `== machine`: no `Machine:` stamp means the handoff predates it; say so once. A different
  machine with its SHA in history is normal; mention it. `BEHIND:` means another machine pushed
  code this checkout lacks: name it in the report as the first thing to pull, and pull nothing
  yourself.
- `== issue #<n>`: read the spec requirements it names.
- After a `repo=NONE` line, run no `gh` command at all, with `-R` or without, even one the handoff
  names: report it as left to run from a repo with an origin.
- `== docs repo status`: uncommitted docs mean the last session ended without a save and are
  probably the real state. A `== <path> (<branch>)` linked worktree is where the task's work is.
- `== work/collab.md (### headings)`: report the open items from the headings and their
  `-> reply at line <n>` or `-> no reply` marks, never from the file's preamble; read a reply's
  line before saying what it answers. Never settle one.
- `== work/decisions.md`: do not reopen a recorded decision without saying so.
  `== work/traps.md`: read the body of any trap that touches the next action.

## 3. Verify against the project

The handoff is a claim to check against the branch and status sections, any file state the
handoff asserts, and the `Verify by:` of each `[~]` item. Report what you find; do not promote
`[~]` to `[x]` (that is `/save`'s job and needs evidence). Where the docs and the repo disagree, the
repo wins; report the discrepancy.

## 4. Report and stop

- Where things stand, briefly.
- What has changed since the handoff, or "nothing".
- Start here: the next action, then every step of the handoff's "then, in priority order" queue,
  in its order, each named as written (a skill such as `/done` by its name). When one, or an open
  question it depends on, says to confirm with or ask someone, report that as a question still to
  ask: a handoff never records the answer.
- `[~]` items, oldest first, with their age, and `TEMPORARY` markers in code about to be touched.
- Blockers, and open questions that gate the next action; after an unpark, the `was blocked on:`
  text and whether it still holds, from what this session saw (the issue's state, the branch, the
  pull request). While it holds, or when you cannot tell, the Blockers line names it: never
  "Blockers: none".
- Parked tasks with their blocker, flagging any that now look unblocked.
- On a shared project, the other owners' branches and open pull requests from `== collaborators`,
  one line each, or "none", and any source it could not read.
- The traps: the project count, and the global and applying counts ("5 project, 30 global of which
  20 apply here"), quoted from the printed lines, never from the session brief. Every project title when there are a dozen or
  fewer, else those that touch the next action; the applying global titles that touch the next
  action. No global file: "no global traps file", once.
- Any unpark swap, both ways, and the `leftovers parked:`, `pull:`, `pushed` or `not pushed:` lines
  as printed.
- With no task (`(none)` or `NO WORK DIR`), when the session brief printed a `Current state:
  <path>: <quote>` line (a per-repo root with its HANDOFF.md), that line, copied whole as its own
  line before any summary of it; never paraphrased.

Wait for the user, even when the next action looks obvious.
