---
name: spec
description: "Writes or revises the project's spec (.claude/spec.md) through an interview, then proposes the issues that deliver it. Use before work starts in a project that requires a spec, or when requirements change."
model: opus
disable-model-invocation: true
---

# Spec

Paths below are relative to the project's `.claude/`.

With `ISSUES=required`, `spec.md` must exist before any task starts; `/start` refuses without it.
With `ISSUES=optional` nothing requires a spec; write one only when asked.

## 0. Resolve

```bash
bash "${CLAUDE_SKILL_DIR}/../resolve.sh" spec
```

A `NO ENV:` or `STOP:` line ends the turn as the line after it says: outside a project there is
nothing to write into. The `docs=` line names the `.claude/` (`spec.md` sits in it), `issues=`,
`tracker=` and, with gh, `repo=`; a `--- local/spec.md` block wins over this file. Read `spec.md`
before asking anything, when it exists.

Answers given up front follow CLAUDE.md's rule; prose answers fill step 1 too ("R3 becomes:
accepts UTF-8 input only"). They never stand for step 2's approval; only an explicit approval in the request
("approved: write and commit it") does. Issues (step 3) are
created only when the request asks for them or someone confirms.

## 1. Interview

For a new spec, ask with `AskUserQuestion`, up to four questions per call, until nothing open blocks
work: the purpose, the requirements with how each is accepted, non-goals, interfaces (inputs,
outputs, data formats), and constraints. Each of those five gets a question of its own, led by
your guess; a section the user was never asked about is not written from a guess: it stays empty
with `- not asked yet` under it, and its question goes under `## Open questions`. For a retrofit,
draft answers from the code first.

To revise a spec, ask what changed. Requirement ids are stable: strike a removed requirement
through, never renumber; a requirement whose meaning changes is struck through and added again
under the next free id, never rewritten in place. The change is recorded in `work/decisions.md`
after the user approves the revised spec (step 2), never before: see step 2.

## 2. Write `spec.md`

```markdown
# Spec: <project>
_Updated <YYYY-MM-DD>_

## Purpose
<what it is and who it is for>

## Requirements
- [ ] R1: <requirement>. Accept: <how it is checked>

## Non-goals
- <item>

## Interfaces
<inputs, outputs, formats>

## Constraints
- <item>

## Open questions
- <question>; blocks: R<n>
```

Always show it and get approval before writing it, even when every answer came up front; without
an approval nothing below runs, and nothing is recorded. An approval given up front in the request
still sees the draft shown first; it then counts as the approval, with no second ask.

For a revision, once it is approved and written, record the change through `/decide` (the Skill
tool, `Skill decide`, with the change and its answer as the argument), so its routing rules and its
check for an entry to supersede apply; never call its `append.sh` directly.

## 3. Propose delivery

A spec is **small** where the config dir's `skills/orchestrate/` exists and one `/orchestrate` can
deliver it within that skill's limit of five
streams, no stream depending on another's output, reviewable in one
sitting, and it has no open question (an open question's issue blocks others, and `/orchestrate`
takes no blocked issue). Anything else is **large**.

Either way, propose issues that each deliver one or more requirements, with their `Depends on`.
Each open question becomes an issue whose Solution reads `Unknown: needs <the answer>`; the issues
it blocks depend on it.

- **Small:** the issues are independent, and one `/orchestrate #<a> #<b>...` delivers them all.
- **Large:** order the issues so the first has no dependencies. They are worked one at a time with
  `/start #<n>`, or in independent batches with `/orchestrate` where the config dir's `skills/orchestrate/` exists.

Once the user approves, create the issues where the tracker keeps them:

- `TRACKER_CLI=none`: one file per issue, `work/issues/<n>-<slug>.md`, in the issue template of the
  project's rules (`rules.md` in a family of projects that share one root). Run
  `bash "${CLAUDE_SKILL_DIR}/../start/issue_number.sh"` once: the first `<n>` is one more than
  the number it prints (1 when it prints nothing), and each further issue counts up from there.
- `TRACKER_CLI=gh`: `gh issue create -R <repo> --title <title> --body <body>`, one confirmation
  per issue; `<repo>` is the docs line's `repo=`, and with `repo=NONE` stop and say which repo to
  `cd` into.

## 4. Commit

Commit in the docs repo, never the code repo:

```bash
bash "${CLAUDE_SKILL_DIR}/commit.sh" '<one line>'
```

It stages only `spec.md`, `work/decisions.md` and `work/issues/`, and stops with a `STOP:` line
when another file is already staged there; quote the line it prints, and on `STOP:` report it and
ask, never unstaging anything yourself.

Next, where step 3 found the spec small, is `/orchestrate` over the issues; otherwise
`/start #<first issue>`.
