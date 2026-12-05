---
name: trap
description: "Records a workspace trap after reproducing it, or promotes or retires one. Use when something bit you, or a recorded trap stops being true."
model: sonnet
---

# Trap

`/trap <what bit you>` records one; `/trap global <what>` records one for every project on the
machine; `/trap promote <title>` moves one there; `/trap retire <title>` retires one. A trap is a
flag that must always be passed, a command that silently does the wrong thing, a path that is not
what it looks like. Temporary code is not a trap (it gets a `TEMPORARY` marker or a hotfix entry); a
fact about one task belongs in its handoff. `/trap` writes only the working docs, never auto-memory.

The global traps are two files that every session reads as one list: the public `traps.md` at the
config repo's root, and a private file. The private file is `private/traps.md` where the clone has a
`private/` folder (where git tracks that folder the commit is the user's, else the file stays on this
machine), else `traps.local.md` in the config
dir (outside the clone, never committed). Every new global entry goes to the private file;
no step adds to the public one. `/trap publish <title>` is no new trap: say there is no publish
step, and stop.

## 0. The addendum

From where the session is, before anything else:

```bash
ADDENDUM=1 bash "${CLAUDE_SKILL_DIR}/shape.sh"
```

It writes nothing. `STOP:` or `NO ENV:` is handled as in step 2. A `--- local/trap.md ---` block
wins over this file, from step 1 on.

## 1. Reproduce first

Traps are trusted as fact for months, so run the reproducer before writing: the smallest command
that shows the behaviour, and its decisive output line. If it cannot run in this session (it needs
a GUI app, another machine, a service that is down), ask with `AskUserQuestion`: record it marked
`Not reproduced: <why>`, or drop it. While that goes unanswered the verdict is the user's: run neither
`shape.sh` nor `append.sh`, write nothing, and ask no question about which file. Never record a
reasoned mechanism as if it were measured.

## 2. Look for it, then scope

Run it from where the session is: never after a `cd`, not even into the project the trap is about
(a family root's STOP is the answer there). `SCOPE=global` for `/trap global <what>`.

```bash
SCOPE=project TRAP_REC='<project or global>' bash "${CLAUDE_SKILL_DIR}/shape.sh"
```

A `STOP: <reason>` or `NO ENV: ...` line (a family root, a `.claude` with no `work/`, no `.claude`,
an owner not in `owners.txt`, a per-repo root) means nothing was read or written: report it and the
instruction line under it and ask; the turn ends there: no `append.sh`, no `mkdir`, no `cd` into a
project of your choosing. Otherwise it prints `local/trap.md` first where one exists, and the
titles under `== titles in <path>` headers: the project file's and each global file's. If an entry
already covers the trap, stop here, before any scope question: say so, or retire it (step 4) and
write the corrected one; never extend it in place. Read no traps file by hand.

Scope: `/trap <what>` writes the project file, `work/traps.md`. When the mechanism is in Claude
Code, Git Bash, the OS, git, GitHub or `gh`, the union merge of shared docs, a cloud session or
concurrent agents, rather than in the project's code or tools, ask with `AskUserQuestion` which
file it goes to, the two options under `shape.sh`'s `== scope question`, in its order. The
mechanism decides `TRAP_REC`: `global` when the trap would bite a session in any project on the
machine, `project` when it bites only through this project's own code, tools or layout. Global (`GLOBAL_TRAPS_PRIVATE`, the private file) is read by every session on the
machine: its wording names no project, person or machine, and it needs an `Applies:` list (`all`,
or a space-separated subset of `windows linux macos`; `windows` only when the mechanism is Git
Bash, MSYS, NTFS or a Windows tool). `/trap global <what>` writes the private file without asking.
When the answer is Global, run the shape block again with `SCOPE=global` before `append.sh`: it
lists every global title, not only those applying on this OS, so check for a duplicate once more.
After `no global traps file here: writing the project file` there is no question: everything goes
to the project file, and the report says why. When the question goes unanswered, write the project
file and quote the `== scope question` lines whole in the report, so the user can move it later.

## 3. Write it

`append.sh` writes the entry in the target file's own labels and line ending; the global format is
plain labels, an `- Applies:` line after the heading, and `Added:` with the slug. Fill the fields:

- `TITLE`: the mistake the trap prevents.
- `APPLIES` (global only): the `Applies:` list from step 2.
- `BITES`: the action that triggers it.
- `INSTEAD`: the correct form.
- `WHY`: the mechanism in one line, ending with the reproducer:
  `Reproduced <YYYY-MM-DD>: \`<command>\` printed \`<line>\`.`, or step 1's `Not reproduced:
  <why>`. The mark goes in `WHY`; `append.sh` refuses a `WHY` with neither.
- `SLUG`: the title in kebab-case.

Quote every value with single quotes, writing an embedded `'` as `'\''`: inside single quotes a
backtick, a double quote and `$` need no escaping, so a title such as `` `sed -i` drops CRs `` goes in
as written.

```bash
SCOPE=project TITLE='...' APPLIES='all' BITES='...' INSTEAD='...' WHY='...' SLUG='...' bash "${CLAUDE_SKILL_DIR}/append.sh"
```

`SCOPE` is the answer from step 2; `APPLIES` is written only to the global file. It prints nothing
on success, except the `global:` line after a global write (step 6). Otherwise:

- `non-ASCII separator outside a code span (...)`: nothing was written. Rewrite what the refusal
  names, run it again once, and say `rewritten: <title> (em dash)` (or `(middle dot)`, or the
  character) in the report; a second refusal stops: report both lines. Promote's refusal is
  handled the same way.
- `NOT APPENDED: <why>` (exit 1): nothing was written. Report the line; the turn ends there. Never
  create the directory, change the file's permissions or write the entry another way.

## 4. Retire

When a trap stops biting, it moves to `traps_retired.md`, with a `Fixed by:` naming the change
(commit id or PR, and date): reverting that change brings the trap back exactly as written. The
copy is written before the entry leaves `traps.md`, and the file is made where there is none.

`/trap retire <text>` (from `/save`, the text is a sweep thread, not a heading): run step 2's
`shape.sh` block first and take `TITLE` from its titles, exactly as listed. When no title matches
the text, quote the nearest one and stop.

A retired entry follows the template at the top of `traps_retired.md` (a middle dot or em
dash in that template is written as ` - `). Without a template, the entry moves as written and
gains a `Fixed by:` line.

```bash
TITLE='...' BIT_WHEN='...' WHAT='...' FIXED_BY='...' SLUG='...' bash "${CLAUDE_SKILL_DIR}/retire.sh"
```

`TITLE` is the heading text exactly. It prints `retired to <path>` (the entry was written to
`traps_retired.md` in that file's format, then left `traps.md`; ` (created)` when the file is new)
and the docs repo's `git diff --stat -- work/`: the only lines removed are the retired entry's.
`no entry headed '### <title>' in <path>`: nothing changed; quote the nearest title and stop.
`NOT RETIRED: <why>` (exit 1): report it as printed; it says what changed.

A global trap has no retired file: the entry is removed from whichever global file holds it.

```bash
SCOPE=global TITLE='...' bash "${CLAUDE_SKILL_DIR}/retire.sh"
```

It prints `removed from <path> (global traps keep no retired file)` and the config repo's diffstat
for that file, or `no global traps file`. It prints no `global:` line: where the diffstat names the
file, git tracks it and the commit is the user's; where there is no diffstat, there is nothing to
commit (step 6).

## 5. Promote

`/trap promote <title>` moves a project entry to the private global file. Run `shape.sh` as in step 2. If
it printed `no global traps file here`, there is nothing to promote to: say so and stop, before
any question. Otherwise find the title among the project titles; then, always, one
`AskUserQuestion` call with two questions: its `Applies:` list (the rule in step 2, your pick first
and marked recommended) and whether the wording must be made generic first (step 2). Ask even when
the answer looks obvious: the move was asked for, the `Applies:` list and the wording were not. If
the entry looks project-only (about this project's own script, path or tool), say so in one line
and promote it anyway. When the panel was dismissed or refused, promote nothing: the global file
is read by every session on the machine, and its `Applies:` list and wording were not agreed. Say
so with the two questions and your picks, and stop. Otherwise it ends in one `promote.sh` call for
the title named.

```bash
TITLE='...' APPLIES='all' bash "${CLAUDE_SKILL_DIR}/promote.sh"
```

It prints `promoted: <title>`, then `moved to <path>` or `copied to <path> (PEOPLE=shared: the
project entry stays)` (no other owner has this global file; the report says it was copied), the
docs repo's `git diff --stat`, the config repo's for a `private/traps.md` git tracks, and the `global:` line.
Check the diffs: the project side removes only the entry's lines (none when copied), the global
side adds only them. `no entry headed '###
<title>'`: quote the nearest title `shape.sh` listed and stop. `already in <path>: ...`: a
global file has that title; nothing changed: report it and stop. `NOT MOVED: in both files; ...`:
the entry was copied but stays in `work/traps.md`; remove it there with the Edit tool. The
non-ASCII separator refusal lists
`  <file>:<line>: <text>` for each line that holds one: rewrite only those sentences in
`work/traps.md`, as in step 3.

## 6. Report

The heading written, retired or promoted, the reproducer and its decisive line (or why it was not
reproduced), the file, and any `rewritten: <title> (em dash)` line. `/trap` does not commit; `/save`
commits the project docs. A global write, retire or promote changes a global traps file,
which `/save` never commits: quote the `global:` line as printed where the script printed one.
Where it names a branch, say the commit is the user's; where it says `not tracked; nothing to
commit`, say so and name no commit. Run standalone, say the
entry is uncommitted.
