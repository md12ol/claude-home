---
name: save
description: "Saves the session into the working docs through /sweep, /decide and /trap, and commits them. Use to save, checkpoint, wrap up or hand off."
model: opus
---

# Save

An argument narrows the save to that focus, except `inside /done`: `/done` step 2 called this
save. Inside `/done`, the sweep runs in mode `done` and asks nothing; its `== route` puts each
unanswered thread in the plan, marked `(sweep`, where `/done`'s gate asks it; nothing unanswered
goes to `/decide` or `/trap`; and step 4 leaves `[~]` alone, since the gate ticks it.

| File (under `docs`) | Rule |
|---|---|
| `<current>/plan.md` | Edit in place: statuses through `edit.sh` (step 4), newly agreed work |
| `<current>/history.md` | Append, newest session first |
| `<current>/handoff.md` | Rewrite in full, keeping `/decide`'s `**Open questions:**` |
| `work/decisions.md` | Only through `/decide`'s scripts, append only; never edit a past entry (the one exception is `/done`'s `Task complete` marker) |
| `work/traps.md` | Only through `/trap`, which adds and retires entries |
| issues | Per `TRACKER_CLI` and `TRACKER_FIRST` (step 5) |

Never read or write another owner's `work/<owner>/`.

## 0. Resolve

```bash
bash "${CLAUDE_SKILL_DIR}/state.sh"
```

Run it from the project, never from inside `.claude/`. Its first line is the resolve line: a `STOP`
or `NO ENV` line is reported as printed, and the save ends there; a `LITE: file=<path>` line sends the
save to **Light mode** at the end of this file, and no numbered step runs; otherwise its values are
`<docs>`, `<project>`, `<current>`, `<parked>` and `<repo>` below, and the state follows.

## 1. State

Step 0 printed it, each part under a `== ` header: every repo's `git status --short` and diffstat
total, and the same for a linked worktree holding the plan's branch (`== <worktree> (<branch>)
plan branch worktree of <repo>`: the task's uncommitted work is there, not in the main checkout),
the plan, the handoff, the plan's issue, the plan's branch (`present in` or `absent from` each code
repo), the head of `history.md`, the tails of `work/decisions.md` and `work/traps.md`, the staging
headings, the `TEMPORARY (` markers (`-- <dir>`, `-- <worktree> (<branch>)` or `-- <dir> branch
<branch>`) and, with `MACHINES=multi`, the `== machine stamp` line. Read them to match their
format and duplicate nothing. A plan section reading `(none)` means no task: say so, skip steps 4
and 6, and do the rest; skip step 7 too unless there is a handoff or `/decide` left open questions,
and then write it in full, its `**Where things stand:**` saying there is no task.

## 2. Sweep

Run `Skill sweep` now, exactly once, in every save, even when nothing seems to need sweeping: the
sweep decides that. Its argument is the mode: `done` with this save's argument `inside /done`,
otherwise `save`. Its step 4 block, `list.sh`, prints `mode=<mode>`, the `== sweep` list and, under
it, the `== route` table step 3 carries out.

That list is the input to step 3, not the end of the turn: continue with step 3 at once, in the
same turn, and carry on through step 9. A save that stops at the sweep's list has saved nothing.
When the sweep returned and no `== sweep` block was printed, it did not finish: run `Skill sweep`
again once, asking for its step 4 block. Still none: the sweep was skipped; say so in the text and
in the brief, and route nothing from memory. Never sweep or ask about a thread by hand here.

## 3. Hand over: the files, `/decide` and `/trap`

Carry out the `== route` lines under the list in `list.sh`'s tool result, one by one: each is
`<destination>: <text>`, and the text is what to write. That tool result is the only input: never
route from memory of the conversation or from prose the sweep wrote. `== sweep (0 threads)`:
nothing to route.

- `fix in its file`: write it into the right file below; a doc or number proved wrong is fixed.
- `plan task` or `plan open question`: the text under the plan's tasks or its `## Open questions`.
- `handoff open question`: the text under the handoff's `**Open questions:**` (step 7).
- `issue (step 5)`: an issue by step 5; only an answer that opens "record it as an issue" or
  "file" goes there, any other Action answer is a plan task. `strike`: strike it where it was
  written, with the reason.
- `Skill decide, answered` and `Skill decide, ask`: all of them in one `Skill decide` call; it
  records the answered ones without asking and asks the rest. A reversal is a new entry.
- `Skill trap`: run the `/trap` command the line holds, once per line. Never edit `traps.md` here.
- `nothing`: write nothing.

A recommendation is written down, never acted on: no issue, `/trap` entry, `decisions.md` entry or
code change follows from one. `/save` never prints a thread's options or recommendation in its own
report, and never answers one itself.

## 4. `plan.md`

- Tick a task by changing its marker and appending to it; never reword the task text, which scripts
  read (`/done` finds the branch in the `Create branch` task). Tick it with this block, one call per
  task, and add a result line under a task with `APPEND='<the line>'` in place of `MARK` and `NOTE`:

  ```bash
  MATCH='<text only that task line holds>' MARK='<x, ~ or a space>' NOTE='<the evidence>' bash "${CLAUDE_SKILL_DIR}/edit.sh"
  ```

  `NO MATCH` or `AMBIGUOUS` (with the candidate lines): nothing changed; run it again with a
  longer `MATCH`.
- Stamp each `[~]` with `(unverified since <YYYY-MM-DD>)`: `MARK='~'` writes that stamp itself.
- Tick `[~]` or `[ ]` to `[x]` only with evidence from this session matching the item's
  `Verify by:`, quoted next to the item: output you saw, or the user saying they ran it. That the
  edit was made is not evidence; neither is its diffstat, nor a "handled" with nothing behind it. A
  `/check` result is evidence only for items whose `Verify by:` it ran.
- Evidence on the task's own line counts as much as a line under it: an `[x]` carrying output in
  either place stays `[x]`.
- Compress the lines under each ticked item to at most 3: what was done, the evidence, where the
  detail lives. The task line and its `Verify by:` stay as written. Evidence goes in `history.md`,
  reasoning in `decisions.md`.
- Append work agreed this session. Strike abandoned items with the reason.
- The plan is edited in place: text a change supersedes goes to `history.md`, never to a new file
  beside the plan.
- Keep each open item to at most 20 lines; merge duplicates. Over about 600 lines
  (`wc -l <docs>/<current>/plan.md`), compress the biggest finished items first.

## 5. Issues and `TEMPORARY`

Deferred work and bugs found in passing, each with what it is, where, and how it shows:

- `TRACKER_CLI=none`: a new issue file `work/issues/<n>-<slug>.md` in the project's issue template
  (`/start` step 1 has the default). Log this session's progress in the current task's issue;
  inside `/park`, no `Parked:` line, which `park/move.sh` writes.
- `TRACKER_CLI=gh`, `TRACKER_FIRST=yes`: report each unfiled, in the brief and in `history.md`, with
  enough detail to file it later. Filing is a separate step with its own confirmation, never a side
  effect of saving.
- `TRACKER_CLI=gh`, `TRACKER_FIRST=no`: stage them in the project's staging files (`work/issues.md`,
  and `work/hotfixes.md` or `work/deferred.md` where they exist), per the template at each file's
  top. File nothing. Under `== work/issues.md entries the plan names`, step 0 printed each entry
  this task works on (its title quoted whole in the plan, or a plan line of its own) with its
  verdict: `-> remove it in this save` means delete that entry now, run
  the `Verify by:` of any plan item that removes it, and tick that item with the output; `-> update
  it in this save` means add a dated line saying where the fix stands. Either way it is never left
  for `/done` as a plan item or a question.

Temporary code needs a `TEMPORARY (` marker at the site, in the form `skills/comment-style/SKILL.md`
gives. `state.sh` listed the markers; report temporary code without one.

## 6. `history.md`

Insert `## <YYYY-MM-DD>: <headline>` below the header, above the previous session. Record the changes with `path:line`, what was and was
not verified, and the uncommitted and unpushed state of each repo and branch from step 1. Never
rewrite an old section.

## 7. `handoff.md`

Rewrite it in full (its whole old text as the Edit tool's old string; Write only when there is no
handoff yet); address it to the next session in the second person, imperative:

```markdown
# Next session: <YYYY-MM-DD>
<the line under `== machine stamp` from step 0, copied as printed; omit with MACHINES=single>

**Where things stand:** a few sentences.
**Start here:** one action, with its file (the path written out, never a variable) and command,
that needs nobody's answer first. A question, or a step that waits on one ("confirm with the
owner, then ..."), goes under `**Open questions:**`; Start here is then the first action that does
not depend on it, or "ask the user the first open question" when every action does.
**Watch out for:** `[~]` items, `TEMPORARY` code, broken state.
**Open questions:** one bullet per question `/decide` could not ask, as it wrote them.
```

Name every path with the values step 0's resolve line printed, written out: `<docs>/<current>/plan.md`
becomes the `docs=` value, a slash, the `current=` value and `/plan.md`. Never `$WORK_CURRENT`,
`$CLAUDE_DIR` or any other variable: the next session reads the handoff as text. Step 8 refuses a
handoff that names one.

State where the task branch stands from the `== plan branch` section, never from the checked-out
branch alone. Keep only what is true now; durable facts go in `traps.md` or `CLAUDE.md`. One `Start here`: a queue
goes under "then, in priority order", so the next session cannot mistake it for the instruction.

## 8. Commit the docs repo

```bash
MSG='<one line>' bash "${CLAUDE_SKILL_DIR}/commit.sh"
```

It prints the staged list and `save: <commit id>`, the line the `/done` gate quotes.

- `save: not committed (...)` whose parenthesis says what to do: do it and run the block again.
  For a `GATED:` Start here, move the waiting step, never reword it only to pass. Any other
  `save: not committed (...)` is git refusing, with its last line: report it.
- `save: nothing to commit`: a full save always has something to commit; find what was not written.
- `NOT A REPO: ...`: nothing was committed; report it.
- `CODE REPO: ...`: not an error. The code repo tracks `.claude/`, so the saved docs stay in the
  code repo's working tree for the user to commit with the code; say so in the brief and commit
  nothing yourself.
- `STOP: local/save.md:<line> replaces step 8; ...`: run the addendum's commands, never this block.
- `STOP: git user.email '<email>' is not in work/owners.txt; ...`: nothing was staged; report it.
- `EOL ONLY: <file>` or `EOL CHANGED: <file> (...)`: say so in the brief.

With `PEOPLE=shared`, nothing under another owner's directory may be in the staged list. This
skill never pushes; a project that pushes its docs says so in its addendum. Never commit project
code; report what is uncommitted.

## 9. Brief

Short enough to scan. The step 2 threads went through step 3: report the outcome, do not reopen
them.

- **Saved:** one line.
- **Settled:** one line per thread resolved, and where it landed.
- **Outstanding:** unfiled findings and `[~]` items first (oldest first, with the verification
  owed), then the handoff's open questions by title, new issues, `TEMPORARY` markers touched this
  session, blockers. One line when nothing is outstanding. An open question is its title alone:
  never its options or a recommendation, which `/decide` already put in the handoff.
- **Next session starts at:** the handoff's action.

Offer `/clear` once; the user runs it. If work continues after the save, the handoff is stale: keep
the docs current and save again before clearing.

## Light mode

Step 0 printed `LITE: file=<path>`: no project setup serves this folder, and that one file is the
whole save. Under `== .claude-handoff.md` it printed the last save, or `nothing saved here`. No
`/decide`, no `/trap`, no plan, history or issues, no commit, no push, no `gh`; nothing creates
`.claude/` or `work/`.

1. Run `Skill sweep` once, with the argument `light`.
2. Run this block, with no Write or Edit of the file. Open items are the `open item:` lines under
   `== route`, as printed after the colon, plus the last save's items still open; `none` when there
   are none. `where things stand:` lines go in that section. Name a command in words, never as its
   literal `git` line, as `/sweep` step 4 says:

   ```bash
   bash "${CLAUDE_SKILL_DIR}/lite.sh" <<'EOF'
   ## Where things stand
   <a few sentences, what is true now>
   ## Start here
   <one action, with its file and command>
   ## Open items
   <one bullet per unresolved thread, or none>
   ## Log
   <one short line for this save>
   EOF
   ```

   `BAD INPUT: <why>`: nothing was written; fix that section and run it again. `NOT LIGHT: <line>`
   or `NOT WRITTEN: <file>` (the file could not be written): nothing was saved; report the line and
   do not retry.
3. A brief report: the file from the `saved:` line, the number of open items, and the Start here.
