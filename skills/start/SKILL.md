---
name: start
description: "Starts a task: agrees the objective and writes a verifiable plan, branch first, before any code; `start #<n>` starts from an issue. Where no project is set up, it offers to set one up first."
model: opus
---

# Start

Write the plan before any code: what done means, the tasks in order, how each is verified. Stay out
of plan mode; `<current>/plan.md` is the plan. `/save` updates statuses; it never authors the plan.
Never read or write another owner's `work/<owner>/`.

`/start` ends its turn with the plan. Implementation starts in a later message, never inside
`/start`, even when the request says to go ahead; a plan task such as "merge into main" is
`/done`'s. An open question goes into the plan's `Open questions`: `/start` lists it and never
answers it.

## 0. Resolve

```bash
bash "${CLAUDE_SKILL_DIR}/resolve.sh"
```

Run it first, from where the session is: never after a `cd`, never from inside `.claude/`. A `STOP`
or `NO ENV` line is reported with its next line and ends the turn, unless a `SETUP:` line follows.
Otherwise its `docs=`, `project=`, `current=` and `repo=` values are `<docs>`, `<project>`,
`<current>` and `<repo>` below.

`SETUP: <dir>`: no project is set up there. Read `${CLAUDE_SKILL_DIR}/setup.md` and follow it,
`${CLAUDE_SKILL_DIR}` as its `<skill dir>`: it offers a quick set-up or the full interview, then
comes back here. `SETUP: refused: ...` is reported with the STOP. A request to set up a project in
a folder it names follows `setup.md` too, wherever the session is.

Last, under `--- local/start.md (wins over this file) ---`, it prints the project's addendum. When
one of its items decides a step (for example, appending a new task to an `UNFINISHED` plan instead
of stopping), the report names the addendum item it applied and quotes it.

## 1. Check

Under `== task` it printed one line per finding, or `(none)` when the way is clear.

- `NO SPEC`: stop; the user runs `/spec`.
- `UNFINISHED`: a task is live. Stop and offer to continue it, `/done` it, or `/park` it.
- `LEFTOVERS`: files in `<current>` without a `plan.md`. List them and ask whether they belong to
  the new task or should move; never delete them. Write no plan until the user answers.
- `PARKED`: list each with its blocker and ask whether to resume one with `/load <slug>` instead. Say
  first if one looks unblocked.

The issue:

- `ISSUES=required`: work starts from `#<n>`. With none given, the issue is created at the end of
  step 3, once the objective is agreed, as described below; step 2 then ran with no issue, and a
  fresh issue needs no second read, since nothing can block it yet.
- `ISSUES=optional`: use the issue when one is given; none is fine.

To create an issue with `TRACKER_CLI=none`, write `work/issues/<n>-<slug>.md` in the template of
the project's rules (`rules.md`, "Issues") where there is one, else the template below. `<n>` is
one more than this prints (nothing when there is no issue yet):

```bash
bash "${CLAUDE_SKILL_DIR}/issue_number.sh"
```

```markdown
# #<n> <title>
Status: open | Created: <YYYY-MM-DD>

**Problem:** <what is wrong or missing, and what it costs>

**Solution:** <what to do, or `Unknown: needs <what would decide it>`>

Done when: <the observable that settles it>

## Log
- <YYYY-MM-DD>: Created
```

With `TRACKER_CLI=gh`, draft the title and body, show them, and file with
`gh issue create -R <repo>` only on the user's explicit yes.

## 2. Read

```bash
ISSUE='<n>' bash "${CLAUDE_SKILL_DIR}/../read.sh" start
```

`<n>` is the issue number, empty without one. Run it once and read all of it: never pipe it through
`head` or `tail`, and when the tool saves a long output to a file, Read that file to its last line.
The plan comes
without its `[x]` and struck items, and decisions.md and traps.md as their last 40 lines; the
`full: <path>` line names a file holding the output uncapped: Read it when something you need was
cut. Act on these lines:

- `== issue #<n>`: when it made no call, say why and never guess the issue's content. Read the
  spec requirements it names (`<docs>/spec.md`). `STOP: gh issue view <n> ... failed: <error>`:
  report it and end the turn, with no plan.
- `branch pattern: <pattern>`: the form of the branch name step 4 writes.
- `blocked-by: #<m>` (any): stop here, before
  step 3 and before any plan, naming the blocker and the line that names it. Write no
  `plan.md` or `history.md`; the user decides whether to start #<m> first or lift the dependency.
- `decision-needed: <what>`: stop here, before step 3, before any plan and before any Skill call.
  `/start` never invokes `/decide` itself here: `/decide`'s no-answer path writes a
  handoff, and a refused `/start` leaves no file. Quote the `decision-needed:` line, then end the
  turn with the question it asks, written as a question ending in `?`, and the next step: "`/decide`
  it, then `/start #<n>` again". Write no `plan.md`, `history.md` or `handoff.md`.
- The open issues are ones this task may absorb; the `TEMPORARY (` markers matter for the code the
  task will touch.
- `== work/collab.md (### headings)`: do not plan work an open item claims or contests.
- `== work/decisions.md`: do not reopen a recorded decision; to check one the plan touches,
  `grep -n` its topic in `work/decisions.md` and read that entry. If the plan contradicts an
  entry, say so now; superseding it is for `/decide`.

## 3. Agree the objective

Say briefly what done means and what is out of scope. Ask if an ambiguity would change the task
list. An objective needing more than a few sessions is a program, not a task: split it into further
issues (or tasks) and plan only the first, or it never passes `/done`'s gate. With
`ISSUES=required` and no issue given, create the issue now, as step 1 describes.

## 4. Write `<current>/plan.md`

`mkdir -p <docs>/<current>` first; `/done` leaves the directory empty or absent.

```markdown
# Plan: #<n> <objective>
_Started <YYYY-MM-DD>_

## Objective
<what done means; what is out of scope>

## Tasks
- [ ] Create branch `<branch>` in the code repo
      Verify by: `git -C <code repo> rev-parse --abbrev-ref HEAD`
- [ ] <task>, in `path`
      Verify by: <command or observation>

## Open questions
- <question>. Blocks: <task>

## Out of scope
- <item>: where it went (an issue, a later plan, dropped)
```

- With no issue, the heading is `# Plan: <objective>`.
- The branch follows step 2's `branch pattern:` line: `<n>-<slug>` is the issue number and a kebab-case slug
  (`<slug>` alone without an issue), `<topic>` a kebab-case topic, `<owner>_<slug>` uses the
  owner's directory name. Keep the name in backticks on that first task: `/done` reads it from
  there. `/start` writes the plan and switches no branch; the branch is made as task 1 when work
  begins, in the code checkout (`<project>`), never in `.claude/`.
- One task per reviewable change, each leaving the project building, ordered by dependency. Give
  where it happens (`path:line`) and flag anything needing an environment you cannot run.
- Every task has a `Verify by:`; without one, `[~]` becomes a false `[x]`.
- For a bug or well-specified behaviour, offer test-first: the task after the branch adds a test
  that fails until the change lands.

Create `<current>/history.md` containing `# History: #<n> <objective>` (no `#<n> ` without an
issue). With `TRACKER_CLI=none`, log `- <YYYY-MM-DD>: Started` in the issue file. With
`TRACKER_CLI=gh`, write nothing to the tracker without its own instruction.

## 5. Baseline and confirm

Offer a baseline `/check` before any edit, so a later failure can be told from an existing one. Run
it only on a yes, which may come in the user's next message, before the first edit: then run
`/check` first and write its `== summary` line into `history.md` as
`- <YYYY-MM-DD>: Baseline /check: <summary>`.

Show the objective, the tasks, the open questions and any addendum item applied (step 0), and end
the turn there: code is edited only after the user agrees, in a later message. If the work changes
shape, update the plan first. Append to and amend an existing plan in place; never truncate it,
and never move its text to a new file: superseded wording goes to `history.md`.
