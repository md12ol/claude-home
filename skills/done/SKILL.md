---
name: done
description: "Closes a finished task: save, /check, review, a gate for every loose end, merge, archive, commit. Use when a task is finished."
model: opus
disable-model-invocation: true
---

# Done

`/save` checkpoints within a task; `/done` ends it and clears the desk. If the objective has grown
past what the gate can pass, close the finished part and `/start` the rest.

## 0. Resolve

```bash
bash "${CLAUDE_SKILL_DIR}/resolve.sh"
```

Run it from the project, never from inside `.claude/`, and read its lines: a `STOP` or `NO ENV` line
is reported as printed; otherwise its values are `<docs>`, `<project>`, `<current>`, `<parked>` and
`<repo>` below. After it come the archive slug (`slug=<slug> from=branch|heading`, or
`NO PLAN: <path>`; `TAKEN:` under it, step 1) and the task branch: `branch=<branch> main=<main>`
(`branch=none in plan`, then `default:`, step 1, or `candidates:`, step 3), then, when the branch
exists locally, `unmerged commits:` and its commits not in `<main>` (none listed: it is merged), and
last `checkout: <dir> (<branch>)`, where step 3's `/check` runs. Never read or write another owner's
`work/<owner>/`.

## 1. The argument

The argument is the archive slug: lowercase, spaces and underscores to hyphens, nothing outside
`[a-z0-9-]`. Read it for intent first:

- It carries its own year-month (`2026-07_api`): that is the directory name; do not double-prefix.
- A path: ask, and write nothing until the user says to.
- An instruction ("only save", "just the teardown work"): follow it. "Only save" means step 2, then
  stop.
- Empty: the `slug=` line step 0 printed is the default; take it and name it in the report.

A slug the argument gave is checked before anything is written:

```bash
SLUG='<slug>' bash "${CLAUDE_SKILL_DIR}/slug.sh"
```

`TAKEN: <dir> exists; slug=<slug>-<n>`, here or under step 0's `slug=` line: that archive directory
belongs to an earlier task. Archive under `<slug>-<n>`, say so in one line before the save
("`<dir>` exists, so this archives as `<slug>-<n>`"), and ask nothing about it; never write into
`<dir>`. A `TAKEN:` from step 7 is the same rule. `BAD SLUG: ...`: ask the user for a slug and
rerun step 1 with it.

`default: <branch> (<why>)` under step 0's `branch=none in plan`: the plan names no branch and
`<branch>` is the only candidate. Take it as the task branch and ask nothing about it; the gate's
branch item and the report each say so in one line: "The plan names no branch; took `<branch>`:
<why>."

`NO PLAN` from step 0 and no parked slug: no task to close. Say so and stop. `NO CHECKOUT:` from
step 0: `/check` cannot run on the task branch. Report the line with its command and stop, before
the save; never switch a checkout yourself.

A slug naming a parked task is unparked first, whether or not its `**Blocked on:**` event has
happened, by this block, never a `Skill load` call:

```bash
SLUG='<slug>' bash "${CLAUDE_SKILL_DIR}/../load/read.sh"
```

It is `/load`'s step 2: the docs pull, the unpark (`UNPARKED, ...`, then `was blocked on: <text>`)
and, with `MACHINES=multi`, the `== machine` check. `STOP: ... holds a plan.md`: `Skill park` the
live task, then run the block again. Any other `STOP:`, an `UNPARK FAILED:` or a `DIVERGED` ends
`/done` there, reported as printed: never archive a task whose copies disagree. Say in the report
when the blocker still held. Then run step 0's block again: its slug, branch and checkout lines
are the unparked plan's. The save below then runs live, in this session.

## 2. Save

Run `/save` through the Skill tool (`Skill save` with the argument `inside /done`), in full, every
time, as the first action once the slug is settled: before `/check`, before the review, before any
gate answer is read. Its sweep runs in mode `done`, asks nothing, and leaves its threads in the plan
marked `(sweep`, for the gate. A handoff minutes old or docs "already saved" change nothing. Its
commit id is the gate's evidence that the save ran.

## 3. Check and review

Run `/check` through the Skill tool, in the checkout step 0's `checkout:` line names (`Skill check`
with the argument `--dir '<that dir>'`), never the test command by hand: its
`== summary: <n> pass, <n> fail, <n> skip, <n> hits` line is the gate's first line, and a hand-run
test has no such line. A failure is a gate item, and it stops the merge (step 5) unless the user
says to merge anyway; it never stops the archive. The order is fixed:
step 2 saved, step 3 checked and reviewed, then the gate.

`/check` prints `== checked commit: <id> (<branch>)`, the commit it ran on: that id is `SINCE` for
`recheck.sh` in step 4.

The task branch is step 0's `branch=` line, never the slug, or its `default:` line (step 1).
`candidates:` with several branches or `none`: ask which branch, if any. When the branch has
commits not in `<main>`, run the built-in `code-review` skill on it (`/code-review <branch>`) and
check the diff against the issue's `Done when` and the spec requirements it names. Every finding
goes to the gate.

## 4. Gate

```bash
CHECK='<the /check == summary line>' REVIEW='<the number of code-review findings>' bash "${CLAUDE_SKILL_DIR}/gate-scan.sh"
```

Leave `CHECK` empty when `/check` did not run and `REVIEW` empty when `code-review` did not;
reading the diff yourself is not a review.

The gate opens with the three lines under `== gate lines` copied exactly as printed, as plain text: each on its own
line, never inside a code fence, with no bullet in front and no backticks around it. `save: none
(...)`: there is no save commit, so no gate: go back to step 2. `save: not a repo (...)`: the docs
are no git repo, so step 2's save wrote them without a commit; the gate goes on. `save: code repo
(...)`: not an error; the code repo tracks the docs, so step 2's save left them for the user to
commit with the code; the gate goes on. Then, after the three lines, one
numbered list of everything outstanding. Its items 1 and 2 are the two lines under `== gate list`,
copied as printed, `1. ` and `2. ` included, whatever they say: a `not run` is a gate item with a
disposition like any other, and a `run` is where its failures and findings hang. After them:

- `[ ]` and `[~]` items, and the plan's open questions, the sweep's threads among them.
- `/check` failures and `code-review` findings.
- `TEMPORARY` markers this task added or relied on, and any whose issue now looks done (with
  `TRACKER_FIRST=no`, also the `work/hotfixes.md` entries). Never remove a marker on inference.
- Issues this task filed, and findings reported but never filed (from `history.md` and the staging
  files of `/save` step 5). Every entry gate-scan prints as `not yet filed` is one item, whichever
  task wrote it.
- Traps that are no longer true.
- `work/collab.md` items, if the file exists, that this task settled or overtook.
- The task branch, and whether it is merged into `<main>`; a `default:` branch with step 1's line.

`gate-scan.sh` printed the mechanical part of that list under `== ` headers (`(none)` or
`(clean)`: nothing there): each `work/deferred.md` entry and each open file under `work/issues/`
is an item like a `hotfixes.md` entry, and a `== plan branch worktree` status with changes is an
item of the task branch's; the rest comes from the conversation, `/check`, the review and step 0's
branch lines.

It is one list, in one numbering: an item from an earlier session, or a sweep thread marked
`(sweep`, is gated like the rest, never set apart under a label of its own. A sweep thread's
recommendation is the recommended option, as CLAUDE.md's question format marks it.

Every item's options are the three dispositions below, a Decision's too: never its answers alone.
For a Decision, Handled carries the answer, `Handled: <answer>`, one option per answer worth
offering (the recommended one first), and Carry forward and Drop stay as options, within the four a
question allows; any other answer goes in the question text, for the user to type.

Ask the user for a disposition for each with `AskUserQuestion` (the gate's own question, not
`/decide`'s), in one round: up to four questions per call, the calls back to back, nothing asked
before or between them. The dispositions are the user's: never choose one, drop a finding or tick
a marker on your own:

- **Handled**: verify it now; a plan item ticks to `[x]` only on that evidence, by the rules and
  the `edit.sh` block of `/save` step 4 (`MARK='x'`). A code fix is one new commit on the task branch, in the checkout step 0's `checkout:` line names.
  Handled on a failing check means the user has dealt with it, not that you make it pass: never
  edit `TEST_CMD`, `LINT_CMD`, `project.conf` or a test to turn a failure into a pass. A failure
  still failing goes in the report as failing; `/done` merges anyway (step 5).
  Once the round's fix commits are made, run this block, `SINCE` being the id of the last `== checked
  commit:` line `/check` printed:

  ```bash
  SINCE='<the commit the last /check ran on>' B='<the task branch>' CHECK='<the gate's /check: line>' bash "${CLAUDE_SKILL_DIR}/recheck.sh"
  ```

  `recheck: yes (...)`: run `Skill check` again, with the same `--dir` argument (the Skill call,
  never `check/run.sh` by hand: the gate's `/check:` line comes from it). `recheck: no
  (...)`: no rerun; the line under it is the gate's `/check:` line and item 1 from then on. A sweep
  Decision answered here goes to `Skill decide`, marked answered, and leaves `## Open questions`.
  Never rewrite the branch's history to tidy it (`reset --soft`, a squash, `commit --amend`, a
  rebase), even when a plan item such as "one commit on the branch" then reads false: say so in the
  gate instead.
- **Carry forward**: as an issue (filed or reported the way `/save` step 5 says for this project),
  or kept in the code as a marker; say so in the archive README.
- **Drop**: record the reason in `work/decisions.md` through `/decide`'s `append.sh`, one call per
  dropped item:

  ```bash
  TITLE='Dropped: <item>' CHOSE='Drop it' WHY='<the reason>' REJECTED='<handle it, carry it forward>' AFFECTS='<files or issue>' SUPERSEDES='' SLUG='<slug>' bash "${CLAUDE_SKILL_DIR}/../decide/append.sh"
  ```

A trap no longer true goes to `/trap retire <title>`. Something blocked on someone else's work is
carried forward, not a blocker. A `/done` that saved but did not archive is recoverable, so
stopping costs nothing. Once every item has a disposition, merge (step 5) and then archive.

## 5. Merge or leave it for the PR

The merge is never a gate item: no gate answer, "carry forward every other item" included, skips
or defers it. Unfinished work does not stop it: the user ran `/done` to close the task, so merge
and name what is unfinished in the report. A `/check` summary with a fail count above 0 does:
`main` would hold a broken build. Ask whether to merge anyway or stop. "Merge anyway" is recorded
as that gate item's disposition, in the report and in `history.md`, and the merge goes on; "stop"
ends `/done` there, with nothing merged or archived. Archive (step 7) only after `merge.sh` printed
its `Deleted branch ...`, `KEPT:` or `SKIPPED:` line, or, with `MERGE=pr`, `delete-merged.sh`
printed its `Deleted branch ...`, `NOT MERGED:` or `KEPT:` line, or when there is no branch.

No branch (step 3's `candidates: none`, or the user answered none): skip this step, say "no task
branch: nothing to merge", and archive.

`MERGE=local`: merge it yourself, in the code checkout. A branch already merged but not deleted
goes through the same block, which finds it merged and deletes it; `SKIPPED: no branch <branch>
here; nothing to merge`: report it and archive.

```bash
B='<branch>' MAIN='<main>' bash "${CLAUDE_SKILL_DIR}/merge.sh"
```

`STOP: uncommitted code`, the changed files and the line saying what to do: the script changed
nothing, and `/done` ends here. Ask whether to commit the code to the task branch, stash it, or
stop, and end the turn on that question: no archive, no docs commit, no "carry forward" chosen for
the merge, never a stash or reset of your own. The next `/done` picks up from the answer. After the
gate's `save: code repo (...)` line, the `.claude/` lines in that list are step 2's docs: the
recommended answer is to commit them to the task branch with the code, so they merge with it.

Otherwise it switches to `<main>`, merges with `--no-ff --no-edit` (a custom message can stop the
merge closing its issue), deletes the branch and prints git's output, `Deleted branch ...` last.
`KEPT: branch <branch> is checked out in <worktree>` last instead: merged, but git cannot delete a
branch a linked worktree holds; report it and name `/cleanup-worktrees`, which removes both, where
the config dir's `skills/cleanup-worktrees/` exists; elsewhere give the user
`git -C <project> worktree remove <worktree>` and `git -C <project> branch -d <branch>`, which remove
both. On a
conflict, resolve it, finish with `git -C <project> commit --no-edit`, run this block again (it
finds the branch merged and deletes it), then `Skill check` again on `<main>` (never `check/run.sh`
by hand) and report it.

`MERGE=pr`: never merge. The branch lands through its PR; opening, pushing or merging one needs the
user's own instruction. Delete the branch only once it is merged:

```bash
B='<branch>' MAIN='<main>' bash "${CLAUDE_SKILL_DIR}/delete-merged.sh"
```

It deletes the branch (git prints `Deleted branch ...`) only when `<main>` contains it; otherwise
it prints `NOT MERGED: <branch> waits on its PR; left alone (...)`, or `KEPT: branch <branch> is
checked out in <worktree>` for a merged branch a linked worktree holds, and touches nothing. A
squash or rebase merge also reads as `NOT MERGED`: check the PR's state with `gh pr view -R
<repo>` and report it; the branch stays until the user says to delete it.

Never delete an unmerged branch: that closes its PR unmerged. A remote copy is for the project's
addendum; this skill pushes nothing but the unpark commit of `/done <parked-slug>` (`/load`'s
unpark, docs repo, from main only).

## 6. Close

With `ISSUES=required`, tick in `spec.md` each requirement whose issues are all closed, counting
this task's own issue as closed, since step 7 or its PR closes it. `TRACKER_CLI=none`: an issue
file is closed when its `Status:` line says so; step 7's `archive.sh` closes the task's.
`TRACKER_CLI=gh`: read each other issue's state with `gh issue view <n> -R <repo> --json state`,
and write nothing to the tracker; a merged PR's `Closes #<n>` does it.

## 7. Archive

```bash
SLUG='<slug>' bash "${CLAUDE_SKILL_DIR}/archive.sh"
```

The `MARKER:` entry it appends to `work/decisions.md` is `archive.sh`'s alone: add no line under it
(no signature, no note), by hand or otherwise. `TAKEN: <dir>; slug=<slug>`: nothing was written or
moved; rerun with the slug it names and say so in one line. `ARCHIVE FAILED: ...`, `EMPTY: ...`,
`BAD SLUG: ...` or `STOP: ...`: no marker was written and no issue closed; report the line as
printed and stop there. `MARKER: already in ...`: an earlier run wrote it; go on. `CLOSED:`,
`LOGGED:` or `NO ISSUE FILE:`: name it in the report; a `NO ISSUE FILE` means the task's issue
file is still to close by hand.

Add a `README.md` to the archive directory: the objective, the dates (first and last session in
`history.md`), the outcome in 2 or 3 sentences, and what carried forward. Leave `<current>` empty.

## 8. Commit the docs repo

```bash
SLUG='<slug>' bash "${CLAUDE_SKILL_DIR}/commit.sh"
```

It prints the staged list and `done: <commit id>`. `NOT A REPO: ...`, `done: nothing to commit`,
`done: not committed (...)` (git's last line) or `STOP: git user.email '<email>' is not in
work/owners.txt; ...`: nothing was committed; report it. `CODE REPO: ...`: not an error. The code
repo tracks `.claude/`: step 2's docs went in with the task branch where step 5's answer committed
them, and step 7's archive, with anything else under `.claude/` still uncommitted, stays in the
code repo's working tree for the user to commit with the code; say so in the report and commit
nothing yourself. `EOL ONLY: <file>`
or `EOL CHANGED: ...`: say so in the report. With `PEOPLE=shared`, nothing of another owner's may
be in the staged list. This commit is never pushed.

## 9. Report

The archive path, the save's commit id (or the gate's `save:` line when there is no commit), each
gate item's disposition, what carried forward, the
`/check` and review results, and the branch (a `default:` one with step 1's line): merged and
deleted, merged and kept in its worktree (`KEPT:`), or waiting on its PR. The `/check:` line is copied exactly as `gate-scan.sh` or
`recheck.sh` last printed it, its ` (unchanged by the fix: docs only)` or `, reused from <time>`
suffix included. Next is
`/start`.
