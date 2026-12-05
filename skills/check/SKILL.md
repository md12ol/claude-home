---
name: check
description: "Runs the project's checks and the comment audit and reports evidence per command. Use when asked to check, test or verify, or by /done and /start."
model: sonnet
---

# Check

`/check` observes and reports. It edits nothing: not code, not `plan.md`, not the working docs.

## 1. Run

`run.sh` sits beside this file (`${CLAUDE_SKILL_DIR}/run.sh`; a project that keeps its own copy has it under
`.claude/skills/check/`, which `${CLAUDE_SKILL_DIR}` then names):

```bash
bash "${CLAUDE_SKILL_DIR}/run.sh"            # the repo you stand in
bash "${CLAUDE_SKILL_DIR}/run.sh" --dir '<checkout>'   # another checkout: /done's argument names it
bash "${CLAUDE_SKILL_DIR}/run.sh" --all      # with SUB_REPOS: every sub-repo
bash "${CLAUDE_SKILL_DIR}/run.sh" --repo <name> --base <ref> --no-audit
```

An argument `--dir <checkout>` goes to `run.sh` as given. Run it once and read all of it: never
pipe it through `head` or `tail`; it caps its own logs, and the `== summary` line comes last.
What it prints is the evidence: a `local/check.md` it prints first is to be followed, and when it
says `== <path> runs the checks`, run nothing else in its place.

`running: <label> (<n>s)` lines mean a suite is working, not hung: wait for it (in the background
past the Bash tool's 10 minutes) and never stop it. `run.sh` ends a command itself after 30 minutes
(`CHECK_TIMEOUT` seconds, where the project sets it) with a `FAIL` that says `timed out after <n>s`;
report that as a failure. Where `timeout` is not installed there is no limit.

When the user asks for a fresh run or says not to reuse the last result, run
`FRESH=1 bash "${CLAUDE_SKILL_DIR}/run.sh"`; otherwise report a `== reused from <stamp>` result as
evidence from that time. The reuse key sees the HEAD tree, the commands and the paths their tools
resolve to, `local.sh` and `run.sh`; it does not see git-ignored files, a tool upgraded in place,
the environment or the shared libraries. When one of those changed since the stamp, run `FRESH=1`.

A `SKIP` and a file under `not covered` were not checked: neither is a pass. `HITS` lines
(`comment-audit`, and `test-audit` when a test file changed) are advisory: report them, fix or
justify each, and never count them as failures.

## 2. Report

One line per command, as printed, then:

- **Failed:** for each `FAIL`, the decisive lines from its printed block with `path:line`. Whether
  it also fails on `main` is unknown unless it was run there; say which.
- **Skipped:** each `SKIP` with its reason. A skip is neither a pass nor a failure: say in those
  words that it is unverified.
- **Plan items:** copy each `plan:` line as printed and, under it, name the evidence lines of this
  run that cover its `Verify by:` (a failing line included), saying in those words whether they
  cover the whole of it or only part; when none do, say what it waits on (an app launch, a device,
  a person looking, a script none of the lines ran), in the `Verify by:`'s own words or, where
  `local/check.md` says, in its words. `plan: none` is copied as the one line. Change no marker.

A failure is a finding, not a refusal: `/done` carries it forward and still archives, `/start`
records it as the baseline, and nothing here blocks a commit or a merge.
