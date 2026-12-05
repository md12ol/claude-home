---
name: decide
description: "Settles an open question: asks, then appends the decision to work/decisions.md. Use when a question needs deciding or a decision is reversed."
model: opus
---

# Decide

The argument is the question. From `/save` it is the Decision threads `/sweep` returned: record the
answered ones without asking, and ask only those `/sweep` could not. Every `decisions.md` entry is
written with `append.sh` (step 3), never by hand. `/decide` makes two script calls: `context.sh`,
then `append.sh`.

## 1. Context

`KEYWORDS` is an extended regular expression, matched without case, of the question's distinctive
words, alternatives joined with `|` (`'cache|timeout'`).

```bash
KEYWORDS='<words of the question>' bash "${CLAUDE_SKILL_DIR}/context.sh"
```

Where it cannot go on (a family root, a `.claude` with no `work/`, no `.claude` at all, an owner not
in `owners.txt`, a per-repo root) it prints a `STOP: <reason>` or `NO ENV: ...` line and the
instruction line under it, and exits 1 having read and written nothing. Report both lines and ask;
the turn ends there: no question, no `append.sh`, no `mkdir`, no `cd`.

Otherwise:

- The first line holds `docs=`, `handoff=` and `tracker=` (and `repo=`), the values the later
  steps use; `handoff=none` means no `handoff.md` is created.
- A `repo=NONE:` line: obey it for the whole session, in every step.
- `local/decide.md`, where one exists, wins over this file; its `ROUTE:` lines are applied below.
  `ROUTE:` lines come from the rules worded with the usual phrases ("not decisions.md", "instead
  of decisions.md", "not decidable"); a `routing: none ...` line means none was worded that way, and
  a routing rule worded otherwise in the addendum printed above applies just the same.
- The matching `decisions.md` entries, whole, and `matches: <n> of <m> entries` (or `no <path>
  yet`). Read nothing else of `decisions.md`. `KEYWORDS: bad regex: <error>`: fix the regex and
  run the step again.

If an entry already decides the question, quote
its heading: the user keeps it (stop, nothing to write) or reverses it, and the new entry names it
under `Supersedes:`. Never reopen a recorded decision silently. A reversal the user states is an
answer: record it as stated, `SUPERSEDES` naming the entry, even when the code no longer shows what
the entry describes; say what you found in the report.

Route before asking, and before any `append.sh` call. Each `ROUTE:` rule (a shared project may
send a decision that binds another owner to a `collab.md` item instead) applies to every thread
that touches another owner's practice, a shared file, or anything the rule names: a file or
layout another owner decided, their tools, their conventions. A rule is never judged away: if a
thread could fall under it, it does. When unsure, route it and say `routed by local/decide.md:
<rule>`. Per thread, quote the rule and say whether it applies. A routed thread is handled the way
the addendum says, and gets no `decisions.md` entry, here or later. Only the threads no rule
routes go on to step 2.

## 2. Ask

One question per thread, in the question format of `CLAUDE.md` (Writing), with a "leave it open"
option. A thread already answered in this session (one from `/save` can arrive answered) is
recorded without asking. Never record a guessed choice. "Leave it open" writes nothing; `/save`
keeps the thread under the plan's open questions.

When it cannot ask, this is the skill's own other path, not a question asked in text: when
`handoff=` names a file, copy each question, its options and the recommendation under `**Open
questions:**` there, one bullet per question, and say so in one line. Record nothing in
`decisions.md`, skip steps 3 and 4, and never end the turn: inside `/save`, the save goes on.
With `handoff=none` there is nowhere to keep them: ask them in text as `CLAUDE.md` (Writing)
says, record nothing, and end the turn.

## 3. Write the entry

`append.sh` takes the shape from the file: the template at the top, or the newest dated entry
where the two differ (the timed `## <date> <HH:MM> - <author> - <title>` heading and the closing
stamp, always on a shared project, which a union merge needs). Separators are ASCII (` - `); the
script also reads an em dash or a middle dot there and writes the dash. Fill the fields:

- `TITLE`: short and specific.
- `CHOSE`, `WHY` (in the terms it was argued), `REJECTED` (each alternative and what ruled it out),
  `AFFECTS` (`path:line` or the area): one paragraph each.
- `SUPERSEDES`: the earlier entry's date and title, or empty.
- `SLUG`: the title in kebab-case.

Quote with single quotes (write `'` as `'\''`).

```bash
TITLE='...' CHOSE='...' WHY='...' REJECTED='...' AFFECTS='...' SUPERSEDES='' SLUG='...' bash "${CLAUDE_SKILL_DIR}/append.sh"
```

It prints, on success, `git diff --numstat` for the file (`<added> <deleted> work/decisions.md`),
or one line saying git has no diff to show (not a git repo, or the file not tracked yet); the entry
is written either way. Other lines:

- `note: the template at the top of <path> is stale; following the newest entry`, or `note: timed
  heading, since PEOPLE=shared`: goes in the report.
- `STOP:` or `NO ENV:` and the line under it: the guard of step 1, nothing written; report both
  and stop.
- `non-ASCII separator in the entry (...): rewrite that sentence (...)`: the entry was refused and
  nothing was written. An em dash or middle dot is refused anywhere; any other non-ASCII run (an
  arrow, a comparison sign, an accented word) only with a space on each side. Fix the field and
  run it again.
- `deletions in work/decisions.md: a past entry changed, ...` (exit 1) and the `  <n>: <text>`
  lines under it: nothing was appended. Report those lines and the decision still to record, and
  end the turn there. Never restore, check out, rewrite or commit the file: a restore drops every
  entry appended since the last save.
- `NOT APPENDED: <why>` (exit 1): nothing was written (the `work/` directory is missing, or the
  file cannot be created or written). Report the line; the turn ends there. Never create the
  directory, change the file's permissions or write the entry another way.

Append only, at the bottom. Never edit a past entry, even a typo in your own: write a new entry that
supersedes it.

## 4. Issues

- `tracker=none`: if the decision settles a `work/issues/<n>-<slug>.md` under `docs=` whose
  Solution reads `Unknown: needs ...`, rewrite that `**Solution:**` line to what was chosen and
  append `- <YYYY-MM-DD>: decided, see "<title>" in decisions.md` under `## Log`. This and the
  handoff's open questions (step 2) are `/decide`'s only edits outside `decisions.md`.
- `tracker=gh`: never edit the issue. Report the comment it needs (`gh issue comment <n> -R
  <repo>`, `<repo>` from the `repo=` value `context.sh` printed) and leave posting it to the user;
  with `repo=NONE`, report the comment's text only.

## 5. Report

Per thread: the heading written (or "routed to <where> by local/decide.md", "left open", or "in the
handoff, not asked", or "asked in text, not recorded"), what it supersedes, any issue updated, and the stale-template note if
`append.sh` printed one. `/decide` does not commit; `/save` does. Run standalone, say the entry is
uncommitted.
