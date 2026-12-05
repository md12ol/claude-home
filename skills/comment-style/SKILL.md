---
name: comment-style
description: "Rules and an audit for code comments and docstrings: a comment says why, never history. Use when writing or editing code, or reviewing comments."
---

# Comment style

**When the project has `comment_style.md` in its `.claude/`, it is the project's rule and wins**
over everything below where the two disagree. run.sh's `read first:` line names that file; Read it
before judging and cite its lines.

A comment describes the code as it is, for someone about to change it: what the code cannot show,
and why it is this way. It never tells how the code got here.

## The test

Delete the comment unless removing it would make a competent reader, new to this code, more likely
to misunderstand or break it. Most functions need none. Match the density of the surrounding code.

Before writing one, remove its reason to exist. Prefer, in order: a clearer name, a different
structure, a validation or assertion, a test, shipped documentation, and only then prose. Renaming
`d` beats a comment saying what it holds; a runtime check beats a warning to call `init()` first;
three tests named after three cases beat a comment describing them. Prose is for **why**, almost
never **what**.

## What earns a comment

- **Why the code is this way**, when a reader could not infer it: why this algorithm, constant or
  ordering. Give the reason in a line or two, in terms of the code now: "sorted by start first,
  because the merge below assumes it".
- A constraint the code cannot show: a precondition the types cannot express, a caller-visible side
  effect. State it as the failure: "panics if the slice is empty".
- A deliberate divergence from a similar sibling, so nobody "fixes" it.
- Temporary code, in one line, with the project's `TEMPORARY` marker: the form its rules give
  (`rules.md`, `CLAUDE.md` or `comment_style.md`), else
  `TEMPORARY (<YYYY-MM-DD>, #<n>): <what breaks without it>`, where `#<n>` is the issue whose
  closure removes it.

## How to write the ones that stay

- Lead with the useful fact, and **state the thing, then explain it, never alternating**: "the port
  and the retry count are logged, so a failure can be found and replayed", not "the port is logged
  so it can be found, the retry count is logged so it can be replayed".
- A claim must be exactly true. An ordering names its key ("sorted by start, then by id"). A claim
  that categorises what it lists gets the category right, or names the groups. Check a claim about
  callers by opening the callers, never by trusting a doc or a neighbouring comment.
- A doc comment's audience never opens this file. It carries the caller-visible contract (errors,
  edge cases, the smallest useful example). Work out who reads an item before calling its comment
  redundant with a neighbour's.
- One condition needs no section heading. Structure a comment only once it has parts.

## What never goes in a comment

| Content | Where it goes |
|---|---|
| The deliberation: alternatives weighed, trade-offs, who decided | `work/decisions.md` |
| What changed, what it used to do, when, after which refactor | the commit message |
| Bugs, follow-ups, TODOs, known issues | an issue, or a `TEMPORARY` marker naming one |
| Authors, dates, issue or ticket numbers, review notes | git history |
| Narration of the next line, or a name restated as a sentence | nowhere |
| Commented-out code | nowhere |
| Counts that rot ("the three backends") | "each backend" |
| "Currently", "for now", "new", "old", "no longer" | what the code does |
| A pointer to a document the reader can't open | the fact itself |
| The date or time of an incident | the commit message |
| A count or measurement taken on one machine or one day | the commit message; the limit the code enforces stays |
| A story that "seen", "reproduced", "bit" and the like introduce | the commit message; a test's incident: the test ledger, where the project keeps one |
| An issue, pull request or commit number as the reason | the reason itself; the number goes in the commit message |
| Quoted speech, or who decided | the project's decisions file |
| "The other machine", "the other owner", anything that assumes how many machines or people there are | "another machine", "each owner" |

The table holds for a docstring and a script's header as much as for a comment.

## Docstrings

**Public API** (anything a published crate, package or library exports) follows its language's
conventions, documenting the contract rather than the implementation:

- Rust: `///` on every public item, a one-line summary, then `# Errors`, `# Panics` and `# Safety`
  sections where they apply, and an `# Examples` section that runs as a doctest. `//!` for crate and
  module docs.
- Python: PEP 257, a one-line summary, then the project's existing style for `Args`, `Returns` and
  `Raises` (Google style if it has none). A module docstring for public modules.
- TypeScript and JavaScript: TSDoc or JSDoc with `@param`, `@returns` and `@throws` on exports.
- Go: a doc comment on every exported name, starting with the name.

**Everything else** used outside its file gets a one-line docstring saying what it does or returns,
plus a line for an error or edge case the caller must handle. Private helpers get none. A script's
header is one line on what it does, plus its usage. Its output contract follows where a caller
reads it: the lines it prints and its exit statuses. A header says what the script does, its usage
and its output contract, and nothing else.

## Tests

Everything above applies inside a test except the ban on history wording ("used to", "no longer"),
which a test may use to name the regression it prevents. Plus:

- **The name explains the test first.** A comment restating what a well-named test checks is
  narration. Where the two disagree, fix the name: a failing run prints it. A surviving comment says
  *why this case*, not *what this asserts*.
- **Keep the failure the test prevents; cut the mechanism.** The line naming what would silently go
  wrong stays; a walk through the setup and assertion goes.
- **A regression test names the behaviour, never the ticket.** "an empty file used to be read as
  one blank row" stays; a bare issue number does not, so the test survives the tracker.
- **The incident goes in the test ledger**, where the project keeps one, else in the commit
  message: what happened, when, on which machine and how often. The comment keeps the failure in
  general terms and the plain `bit` tag; the `test-style` skill says where the ledger is and how
  an entry is written.

Fixture builders are ordinary functions with ordinary preconditions.

## Extension markers

When adding a feature means touching several sites in a fixed order, mark each with
`ADD A <THING> STEP <n>` and name the fork where a chain branches. Find them with
`git grep -nE "ADD AN? .* STEP [0-9]"`. Never write the prefix in prose, tests included.

## Scope

A comment-only change contains nothing but comment changes. A comment that reveals a real problem
is an issue, not a longer comment.

## Audit

The files are the ones the request names; with none named, run it bare and it takes the branch's
code files changed against the merge base with the first of `origin/HEAD`, `origin/main`, `main`
or `master` that resolves, committed or not; when it prints `no files`, ask which files. A file
with no extension (a hook named `pre-commit`) is only audited when named. Run it before reading or
judging any comment:

```bash
bash "${CLAUDE_SKILL_DIR}/run.sh" <files, or nothing>
```

`NO ENV: ...` means no project setup was found: report the line and stop. Otherwise it prints
`rules: <path>`, then `audit: <path> covers: <extensions>`: the project's own
`checks/comment_audit.sh` where it exists, else `audit.sh` beside this file. For each file it prints
the command it ran and the audit's output, or `not covered: <file>` where the project's audit reads
other languages: review that file by hand against the rules and say it was not audited. The report
names which audit ran on which files.

Answer only the hits inside the scope the request names, each with `path:line` and the rule it
breaks: fix or justify it, or on a report-only or review request, propose the fix without making it.

The global audit also reports comment density; trim a file denser than its neighbours first. Test
files (by name, or a Rust file after `#[cfg(test)]`) get the test rules: history wording is allowed,
a comment restating the assertion is not. It reports a script header over 20 lines, and reads a
named Markdown file (a `SKILL.md`, an agent file) for stories in its prose.

Before a commit, read the lines it adds:

```bash
bash "${CLAUDE_SKILL_DIR}/run.sh" --staged
```

Each added comment line that holds a date, a measurement, an incident, an issue or commit number
as the reason, who said or decided, or a count of machines or people is refused, and so is each
added prose line of a `SKILL.md` or `agents/*.md` that tells an incident or says how long
something took (`took 9 s`). An edited line is an added line: one whose code changes beside an
old comment, and each line of a paragraph wrapped anew. It prints
`<path>:<line>: [<kind>: <what to write instead>; ...] <the line>` for each, then one
`comment-style: refused: ...` line, and exits 1; a commit hook that calls it refuses the commit.

Not refused: a line the commit leaves unchanged; a line it moves or indents, where the same commit
removes the old one (a copied file removes nothing, so its lines count as added); a `TEMPORARY (`
marker that opens its comment, and the two comment lines under it; fixture data, and a line the
scan cannot place in code for certain; a file under a `vendor`, `vendored`, `third_party`,
`third-party` or `node_modules` folder, and a `*.min.js` or `*.min.css` file. A merge,
cherry-pick, revert or rebase step being concluded is not read.

A line that tells a story: move the story to the commit message and leave what the code does and
why. A line that tells none has two routes: put the literal date, number, duration or issue
reference in backticks, which are not read (the literal and both its backticks on one line), or
reword it. Then stage and run it again.
