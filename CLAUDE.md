# Rules for every project on this machine

Project rules live in each project's `.claude/CLAUDE.md` (and, in a family of projects that share
one root, `.claude/rules.md`). A project rule wins over these.

## Evidence

- Plan markers: `[ ]` pending, `[~]` done but not verified, `[x]` done and verified. Never `[x]`
  without evidence.
- Tick a plan task by its marker and a result line; never reword the task or delete its `Verify by:`.
- Report progress only from evidence in this session, such as test output or a diff. Say plainly
  what is unverified or skipped.
- Use absolute dates. Reference code as `path:line`.

## Writing

- Ask with `AskUserQuestion`, every skill alike. Each question: one plain sentence on what it is
  about and why it matters (`path:line` where there is one), then the question; two to four
  options, the recommendation first and marked `(Recommended)`, each with a short note on what it
  costs. Name the subject, never a bare number ("Gate 3"). When a default is obvious, take it and
  say so. A question asked in text instead (the tool refused or unavailable, and the
  skill names no other path) ends the turn: the options and your recommendation, then one sentence
  ending in `?`, never a statement or the options alone; nothing that waits on the answer is
  written or committed.
- Answers given up front: a request that holds `Answers:` lines, or answers in prose what a skill
  would ask, is answered, as if given to `AskUserQuestion`; ask only what it leaves open. A prose
  answer that names what to change but not its new value is not an answer. An approval a skill
  asks for is still asked.
- Edit an existing file with the Edit tool, never `sed -i`, a shell rewrite or a whole-file Write:
  on Windows those turn a CRLF file LF or an LF file CRLF.
- Most code gets no comment. A comment says what the code cannot show, including why it is this way;
  history and deliberation go in commit messages and `decisions.md`. Public APIs follow their
  language's doc conventions; other docstrings are one line. The `comment-style` skill has the rules
  and an audit; run its audit on the changed files before every code commit.
- A unit check stays only if it already bit, guards a parsed contract, guards safety or catches a
  platform trap. The `test-style` skill has the rules and an audit; run its audit on the changed
  tests before every commit that touches tests. Fold a new check into an existing case (a row in a
  table, an assertion on a fixture run that already exists).

## Memory

Never write to auto-memory (`~/.claude/projects/<folder>/memory/`): it stays on one machine, is never
committed, and no other machine or person sees it. Write each fact where its lifetime lives:

- About one task: its handoff or plan. About the project: its `.claude` working docs (`/decide`,
  `/trap`, `decisions.md`) or its `.claude/CLAUDE.md`. These are committed, so every machine and
  every owner reads them.
- A rule for one machine only: that machine's `~/.claude/rules/<topic>.md`, in a file of its own,
  never one that is a link into the clone.
- How the user wants Claude to work in every project: this file, or `private/rules/<topic>.md`,
  through a commit to the config repo, where the clone's own repository tracks `private/`:
  `git -C <config dir>/hooks ls-files :/private` then lists files under it. In any other clone
  (it lists nothing, or `private` alone): the config dir's `rules/<topic>.md`, in a file of its
  own, with no commit.
- A folder with no project setup: its `.claude-handoff.md` (light `/save`).

When the user asks you to remember something, say which of these files it went to.

## Working with the user and agents

- Only the machine's config session, or a session the user started in the config repo to change it,
  edits the config repo's checkout or switches its branch. Any other session that needs a change
  there files it with `/michael`, which hands the issue to the config session where one is named;
  where none is named or reachable, the issue waits on the tracker. A rule that Memory sends to
  the config dir's `rules/` is no change to the config repo: any session writes it.

## Skills and project shape

The shared skills (`start`, `save`, `load`, `park`, `done`, `check`, `decide`, `trap` and the rest)
live in the config dir's `skills/`; run their scripts only through the skill's own folder, never a path built
from `~/.claude`, which under a `CLAUDE_CONFIG_DIR` copy is the wrong config. Each reads the project's `.claude/project.conf` for mechanical switches.
When `.claude/local/<skill>.md` exists, the skill reads that addendum before its first step and
follows it; the addendum wins on conflict. These skills are user-only commands that never appear
in Claude's skill list: `/ask`, `/done` and `/spec`. When one of them fits, name it for the
user to type; no skill, addendum or Claude can start it.

- A skill's fenced bash blocks run exactly as written, each in one Bash call, with no line dropped,
  merged or rewritten. Fill only the `<...>` and `'...'` placeholders. Claude Code replaces
  `${CLAUDE_SKILL_DIR}` with the skill's folder as the skill loads, so its blocks arrive with the
  path written out: never set or prefix a `SKILL_DIR` variable. An addendum is not filled: there
  `$SKILL_DIR` is the skill's base directory, printed as "Base directory for this skill", typed
  into the command in its place (forward slashes on Windows).
- Shell state does not persist between Bash calls: a value a skill needs comes from a script's
  output, or from `skills/env-lib.sh` sourced by the script the block runs, never from a bare
  `$VARIABLE`.
- `gh` always gets `-R <owner/repo>` from `TRACKER_REPO`; when that is empty, the skill stops and
  says which repo to `cd` into.
