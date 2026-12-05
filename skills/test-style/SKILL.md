---
name: test-style
description: "Rules and an audit for unit tests: a check stays only if it guards something that can really break. Use when writing or editing tests."
---

# Test style

A unit check costs time on every run and attention on every failure. It earns both only when a real
change could make it fail for the reason in its name. Ask of each check: **what would have to go
wrong for this to fail?** If the answer is "someone rewords a sentence" or "nothing a real change
would do", it does not go in.

## The keep bar

A check stays only if it meets at least one of these:

1. **It already bit.** A fix commit, a trap, a decision or a failed end-to-end run names the bug it catches.
2. **It guards a parsed contract.** Another script or skill parses this output line (`docs=`,
   `STOP:`, a gate line). Name the consumer by its file and what it reads; a line number is
   optional.
3. **It guards safety.** Destructive or irreversible behaviour: the command guard, pushes, data loss.
4. **It catches a platform trap.** A recorded Windows or Git Bash trap: CRLF, `/tmp` paths,
   junctions, cp1252, `cygpath`.

## Cut by default

- A check that pins a doc's wording. Behaviour is graded by running the real thing, not by its prose.
- A duplicate of another check or of an end-to-end test. Test a shared script once, in its home file; a
  caller's tests cover only what the caller adds.
- A test of the test helpers or of the fixture itself.
- A failure no realistic change could cause: usage lines, a negative twin of every branch, the
  default value of a setting.

## How to write the ones that stay

- A comment above each check, or above a block of checks on one fixture, is its reason line: one
  generic clause saying what would break, then in brackets each part of the keep bar it meets:
  `bit`, `contract: <the consumer>`, `safety` or `platform: <the trap>`, several separated by `;`
  or `|`, as in `# guards: a wrapped line is cut at its first line (bit)` or `(safety; bit)`.
  Never the incident: what happened,
  when, on which machine and how often go in the test ledger, where the project keeps one, else
  in the commit message.
- One run of the code per fixture state, asserting several things about its result. Never rerun
  it to read one more line.
- Write the input so broken code gives a different answer; a check that passes either way is a cut.
- Share fixtures: build each once, from a template where setup is slow, and mutate it rather than
  building a new one per scenario.
- Keep the suite within the project's time budget; a new check that adds a run says why.

A project's own forms (the comment's wording, its helpers, its suite and budget) go in its
`.claude/local/test-style.md`, which `run.sh` prints first and which wins over this file.

## The test ledger

The incident behind a check tagged `bit` goes in the test ledger, a file that never ships with
the code: `private/test-notes.md` in a repo that has a `private/` folder, else `test-notes.md` in
the config dir (`${CLAUDE_CONFIG_DIR:-$HOME/.claude}`); the incidents behind the tests a clone
ships with are not part of the clone. Its format: a `## <path>` heading per test
file, the path as the repo gives it; under it a `### <name>` heading per check, the name as the
check's first argument is written; under that the incidents, one `- ` line each. The audit looks
up the first check under each `bit` reason and names the heading to write where it finds none;
without a ledger it looks nothing up. It looks checks up only in a test file that has a section
in the ledger: for a file with `bit` tags and no section it prints one `note:` line, which is no
hit.

## Audit

The files are the ones the request names; with none named, run it bare and it takes the tests.sh,
test.sh and *_tests.sh files changed against `main`, committed or not:

```bash
bash "${CLAUDE_SKILL_DIR}/run.sh" <files, or nothing>
```

It is advisory: each `audit: <file>:<line> <reason>` line names a hit. Fix or justify every hit,
each with `path:line` and the rule it breaks.
