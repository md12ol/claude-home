---
name: sweep
description: "Sweeps the session for what was discussed but never landed and asks about each thread. Use when asked whether anything was missed, and from /save."
model: opus
---

# Sweep

Find what this session discussed but never landed, ask the user about each thread, and print the
list through `list.sh` (step 4). The sweep itself writes nothing and runs nothing to settle a
thread: no file, no commit, no tracker, no check.

The argument is the mode: `save`, `light` or `done` from a caller (`/save`, a light `/save`, the
`/save` inside `/done`), none when run on its own (standalone). Step 4 passes it to `list.sh`,
which prints it back as `mode=<mode>`; every branch below keys on it.

## 0. Resolve

With a mode, skip this whole step: `/save` has just printed what it reads. Standalone, run this one
block, from where the session is, even after `/load` or `/check` printed the same docs: step 4's
`list.sh` prints no list in a session where this block never ran.

```bash
bash "${CLAUDE_SKILL_DIR}/../save/state.sh" sweep
```

Its first line is the resolve line (`docs=...`, `STOP: ...` or `NO ENV ...`), with the line after
a `STOP` or `NO ENV` saying what to do, and a `local/sweep.md` addendum when the project has one.
After a `docs=` line it prints the git state, then the plan, the handoff, the head of `history.md`
and the tails of `work/decisions.md` and `work/traps.md`, each under a `== ` header: read them
there, and read no file by hand. After `NO ENV` or `STOP` there are no working docs here: sweep
the conversation alone, say so once, never `cd` on your own, and ignore whatever follows.

## 1. List the threads

Read the conversation from its start. List every thread it raised that did not land:

- approved, then dropped
- found in passing, never recorded
- asked, never answered
- recommended, with no verdict from the user
- a follow-up promised, by the user or by Claude ("I'll check X", "we should Y later")
- corrections that invalidate a written doc or a quoted number
- work started but not finished
- wanted, but ruled out for now
- new traps, and traps this session made untrue

- Threads come from this conversation only: the working docs step 0 (or `/save`) printed are for
  checking threads, never a source of them.
- A thread is settled only by a verdict or a file write in this conversation; the plan or a
  decision naming the area does not settle it.

Never run a command to settle a thread (a count, a grep, a test): list it as the conversation left
it.

## 2. Sort

Each thread gets exactly one kind; never a guessed answer:

- **Settled**: the answer is in the conversation and only needs writing down, including a doc or
  number the session proved wrong. Not asked.
- **Decision**: the user must choose. One the user already answered in the conversation carries
  that answer and is not asked again.
- **Action**: work agreed, started or promised, by the user or by Claude, and not finished.
- **Trap**: a workspace behaviour that bit and will bite again, or a recorded trap that stopped
  being true.

One event is one thread, even when it fits two kinds: a trap that also left damage to repair is
one Trap line that names the repair, never a Trap and an Action. Where two kinds fit, take the
first of Decision, Trap, Action, Settled.

## 3. Ask

First run step 4's block with `DRY=1` before `MODE=`, the threads as drafted, every one still
`unanswered: <recommendation>` where it has no answer yet. Its `DROPPED:` lines are not threads:
drop them now, unasked. `BAD LINE:` lines are rewritten. Then ask about the kept ones.

Ask about every Decision without an answer, every Action and every Trap with `AskUserQuestion`, up
to four questions per call, in as many calls as it takes, the most consequential first. Each
question carries enough context to answer cold: what was said, where (`path:line` or the turn),
and what leaving it costs. Lead with your recommendation, marked as such. The options:

- Decision: the real options with their costs, and "leave it open".
- Action: "do it now", "record it as a plan task", "record it as an issue", "drop it", and the
  answer line keeps the option's words, which `/save` routes by. Mode `save`: no "do it now",
  since a save records and does no work.
- Trap: "record it with /trap" (a recorded trap that stopped being true: "retire it with /trap
  retire"), "drop it". Asked in mode `save` too.

Mode `done` or `light`: ask nothing. Mark every Decision without an answer, every Action and every
Trap `unanswered: <recommendation>`; `/done`'s gate (or the light handoff's Open items) takes them.

A panel that comes back "the user sent a message instead" was not answered: read the message; where
it settles a thread, take it as that thread's answer, then ask the rest again once. A second
dismissal or a refused panel: mark every unasked thread `unanswered` with its recommendation.

## 4. Print the list

Run this block in every case and every mode, with threads or without, and before any other tool
call, `Skill decide` and `Skill trap` included. `MODE` is the argument, empty when there is none.
Its middle line stands for one line per thread, repeated as often as there are threads, or for no
line at all when there is none; the `MODE=` line and `EOF` stay as written:

```bash
MODE='<save, light, done or empty>' bash "${CLAUDE_SKILL_DIR}/list.sh" <<'EOF'
<Settled|Decision|Action|Trap>: <the thread, one line, with path:line where there is one> -> <the answer, or unanswered: <recommendation>>
EOF
```

Name a command in a thread in words ("the hard reset", "the push to main") where you can: the
guard hook reads this block's heredoc as `list.sh`'s data, `MODE=` prefix included, but the lines
are read again later as text, where a literal command line invites running it.

`DROPPED: <line>`: not a thread; the dry run of step 3 already kept it from being asked. `BAD LINE: <text>` or `BAD MODE: <mode>`
(exit 1, no list): rewrite that line or `MODE` and run the block again. `STEP 0 NOT RUN: ...`
(exit 1): run step 0's block as that line says, recheck the threads against it, then run this
block again; when step 0 printed `STAMP NOT WRITTEN: ...`, report that line and this one instead,
since a rerun fails the same way. That tool result is the sweep's whole result: a thread not under `== sweep` is lost.

Then, by the `mode=` line:

- `mode=save`, `mode=done` or `mode=light`: the list, and the `== route` under it, are the
  caller's input, not the end of the turn. Go on with `/save` step 3 (light: its step 2) in the
  same turn, with no closing message and no question whether to go on. `mode=done`: say in one
  line that the gate asks them.
- `mode=standalone`: carry out the "do it now" answers, run `/trap` for each trap answered
  "record it with /trap" and `/trap retire` for each answered "retire it with /trap retire", and
  `/decide` for each Decision answered in a panel, in this session. Settled lines and "record it"
  answers wait for a save: say "run /save now" in one line.
