# One home for every project's Claude Code setup

Shared skills, hooks, universal rules and the hook wiring of `settings.json`, kept in one git clone
and linked into `~/.claude`, so every session on the machine uses them. `~/.claude` stays Claude
Code's own folder (sessions, caches, credentials, `projects/`). Below, `<clone>` is the folder you
cloned into and `<config dir>` is `~/.claude`, or `$CLAUDE_CONFIG_DIR` when that is set.

## Requirements

- **bash 4 or newer.** Tested with Git Bash on Windows and on Linux. macOS is untested: its stock
  bash is 3.2, and several scripts use bash 4 features. `install.sh` stops with one line under an
  older bash.
- **git.**
- **Python 3** (`python3`, `python` or the `py` launcher). `install.sh` needs it to write
  `settings.json`, and the command guard hook needs it to read each command; without one the guard
  lets every command through.
- **`gh`**, signed in, for the tracker features: projects that keep their issues on GitHub
  (`TRACKER_CLI=gh`), the issue and pull request lines in the brief and `/load`, and the issue
  skill.
- **`shellcheck`**, only to lint the scripts the way `.shellcheckrc` expects:
  `shellcheck -S warning hooks/*.sh githooks/* install.sh skills/*.sh skills/*/*.sh tests/*/tests.sh`.

## Install

```bash
git clone https://github.com/md12ol/claude-home.git <clone>
bash <clone>/install.sh
```

`install.sh` can be rerun at any time and changes nothing that is already in place. Where
`CLAUDE_CONFIG_DIR` is set it works in that folder, wherever this page says `~/.claude`. It:

- links `~/.claude/CLAUDE.md`, `hooks/` and `skills/` to the clone (native symlinks; on Windows,
  Git Bash makes them, which needs Developer Mode on or Git Bash run as administrator); an entry
  that was already there is kept as `<name>.pre-global`, and skills of your own found in it are
  named so you can move them into the clone yourself;
- links each `private/rules/*.md` of a clone that has that folder into `~/.claude/rules/` (see
  "Rules for one machine");
- moves the app-managed `~/.claude/skills/synced/` into the clone (ignored there), so `skills/`
  can be one link;
- seeds `~/.claude/settings.json` when there is none. Claude Code rewrites that file itself, so it
  is written, not linked. An existing file is left alone and any difference reported;
- sets `core.hooksPath=githooks` in the clone, so `githooks/pre-commit` refuses a commit to the
  clone that stages non-ASCII separators (en and em dashes, middle dots, ellipses), CR bytes in a
  skill, hook or doc, the machine-specific `permissions.allow` and
  `permissions.additionalDirectories` keys in `settings.json`, a file never to be tracked
  (`settings.local.json`, `.credentials.json`, `skills/synced/`, `__pycache__/`, `*.pyc`), or an
  added comment line that tells history.

`bash <clone>/install.sh --settings` merges into an existing `~/.claude/settings.json`. The clone's
`settings.json`, then the choices `/setup` saved in `~/.claude/setup-settings.json`, are laid over
it: each top-level key they set replaces the live one whole (`hooks` included; `permissions` is
merged key by key), a key set to `null` is removed, and every other live key stays.
`permissions.allow` and `permissions.additionalDirectories` are never touched. The previous file is
kept as `settings.json.pre-global`, unless install seeded it itself (`settings.json.seeded` beside
it holds the seed's checksum): of an unchanged seed no copy is kept, and a seed you changed since
is kept as `settings.json.pre-merge`.

## Uninstall

```bash
bash <clone>/install.sh --uninstall
```

It removes the links and puts back whatever was moved aside. A `settings.json.pre-global` is put
back, after a live file changed since install is copied to `settings.json.pre-uninstall`. With no
earlier file, the `settings.json` install seeded (marked by `settings.json.seeded`, which holds its
checksum) is removed, after being copied to `settings.json.pre-uninstall` if it changed since. A
`--settings` merge into a seed you changed keeps the previous file as `settings.json.pre-merge`,
which uninstall does not put back. A `settings.json` of your own that install left alone stays as
it is. So do the clone and the config dir's `setup-settings.json`, `auto-update`,
`worktrees-root` and any rules files of your own in `rules/`, which Claude Code still loads.

## First run: /setup

Every skill is installed. In a session, `/setup` asks with question panels which optional parts to
set up, and only the values they need: automatic updates, a `private/` folder in the clone,
the folder that holds every project's git worktrees, and each setting you may want to
change from Claude Code's default, one group at a time. It does each step itself: it makes the
worktree folder and saves it in `<config dir>/worktrees-root`, and saves the settings to
`<config dir>/setup-settings.json`. It
ends by naming the one command to run, `bash <clone>/install.sh --settings`. Rerun it to change an
answer. A skill that needs a value it does not have says so and stops.

With no worktree folder saved, a project's worktrees go in `../<project>-worktrees`, beside its
checkout; a `WORKTREES` line in the project's `project.conf` wins over both.

## Your private folder

A clone can hold a `private/` folder for what is yours: `settings.json` (a layer of settings that
`install.sh --settings` lays over the clone's own), `traps.md` (your own global traps), `rules/`
(your own rule files, which `install.sh` links into `<config dir>/rules/`), `pre-commit` (your own
extra checks, run by the commit hook) and `test-notes.md`
(the test ledger: the incident behind each test check tagged `bit`, under a heading per test file
and per check; the incidents behind the shipped tests are not part of a clone). `/setup` makes the folder and never writes over a part that is
already there. It stays on this machine unless you keep it in a repo of your own, and updates
never touch it. Creating it changes one thing: your own traps are written to `private/traps.md`
instead of `<config dir>/traps.local.md`, whose entries `/setup` copies over.

## The universal rules

The clone's `CLAUDE.md`, linked as `<config dir>/CLAUDE.md`, holds the rules every session follows;
a project's own `CLAUDE.md` or `rules.md` wins over them. In short:

- Evidence: a plan task is ticked `[x]` only with evidence, and progress is reported only from
  this session's output; dates are absolute and code is referenced as `path:line`.
- Writing: questions go through `AskUserQuestion` with a recommended option; an existing file is
  edited with the Edit tool, never `sed -i`, a shell rewrite or a whole-file Write; a comment says
  what the code cannot show, never history; a test check stays only if it already bit, guards a
  parsed contract, guards safety or catches a platform trap. Comments and tests are audited
  (`comment-style`, `test-style`) before a commit.
- Memory: never Claude's auto-memory; each fact goes where it lasts: a plan or handoff, the
  project's working docs or `CLAUDE.md`, or a rules file.
- The clone: only the config session (see "Filing an issue"), or a session you start in the clone
  to change it, edits it; any other session files an issue with `/michael`.
- Skills: their bash blocks run as written, `gh` always gets `-R` from `TRACKER_REPO`, and `/ask`,
  `/done` and `/spec` run only when you type them.

## Rules for one machine

A rule that holds on one machine only (which editor opens a file there, say) goes in
`<config dir>/rules/<topic>.md` on that machine. Claude Code loads each file there at the start of
every session, like `CLAUDE.md`, unless its frontmatter scopes it to `paths:`. `install.sh` never
changes a file of yours there, so nothing you write in a file of your own is shared or committed; a
file there that is a link into the clone's `private/rules/` (below) is the clone's. Keep each file
short, since all of them load every time.

Rules to share across your own machines can live in the clone's `private/rules/`. `install.sh`
links each `*.md` file there into `<config dir>/rules/`, beside your own, and removes the link of
one you have since deleted; `--uninstall` removes those links and leaves the rest of the folder.
A file of yours with the same name stays, and the clone's is then not linked.

## How a project plugs in

A project keeps a small `.claude/`. Run `/start` in a folder that has none and it offers to set one
up: a quick set-up (`project.conf` with `ISSUES=optional`, `work/`, and `.claude/` as a git repo of
its own, ignored by the code repo), or an interview that also writes the project's `CLAUDE.md` and
`commands.conf`. In a folder with no manifest the interview also scaffolds the code: a Rust crate
or a Python package, and for any other language only the files you name. Once `project.conf`
exists, the command guard refuses Claude's commits on `main` in the code repo (`BLOCK_MAIN=no`
turns that off). In a subagent's call (the Agent tool, a workflow agent) the guard refuses what it
would ask you about, with a hint for the agent; for a delete the hint names `skills/scratch.sh`,
whose `new` makes a clean folder in a scratchpad and whose `rm` deletes only inside one or a mktemp
folder.

| File | Purpose |
|---|---|
| `project.conf` | mechanical switches: `/start` writes it, or `cp <clone>/project.conf.example .claude/project.conf`, then edit; a missing file means every default |
| `CLAUDE.md`, `rules.md` | the project's rules; they win over the universal `CLAUDE.md` |
| `local/<skill>.md` | an addendum a global skill reads before its first step; it wins on conflict |
| `commands.conf` | `ALLOW`, `BLOCK`, `WARN` or `ASK <regex>` lines the command guard applies before its own rules |
| `work/` | the working docs: the current task's plan and handoff, issues, `decisions.md`, and the traps that bite only this project |
| `settings.json` | attribution and the permission rules that hold on every machine |

`/start`, `/save`, `/load`, `/park` and `/done` keep `work/`. A folder with no `.claude/` still gets
a light handoff, `.claude-handoff.md`, from `/save`.

`work/collab.md`, where it exists, holds items between owners: each item is a `### ` heading and
its text, a `*#<n> - raised <date> ...*` line marks it raised, and any text after that line is
its reply; a `#` or `##` heading ends the item. `/load` lists the items and which have a reply,
`/start` plans no work an open item claims, `/done` names the items a task settled, and a `/decide`
addendum may route a decision there.

The hooks find the project's `.claude/` by walking up from the working directory; inside a linked
git worktree they start from the main checkout. `hooks/lib.sh` holds that contract, and
`hooks/env.sh` prints it for the skills. Usually the `.claude/` sits in the project's own folder.
It may sit one folder up instead: a project whose `SUB_REPOS` lists the code repos beside it, or
a family root (a `.claude/` with a `project.conf` but no `work/`, often with shared `rules.md`)
above projects that each keep their own `.claude/`; `/start` there stops, and below it offers the
set-up. It never offers one in the home folder, the worktree root, or a folder above projects.

## Traps

A trap is a short entry for something that bit once and will bite again. The ones that bite in
every project are read from two files as one list: `traps.md` in the clone (the entry format and
no entries; generic ones may arrive with updates) and `<config dir>/traps.local.md` (yours, outside
the clone, so it never blocks an update). Each entry has an `Applies:` list (`all`, or some of
`windows linux macos`); the session brief, `/load` and `/start` read the entries for this OS.
`/trap global` writes to your file and `/trap promote` moves a project's entry up into it.

## Updates

At each session start the hook fetches the clone (bounded, and at most every ten minutes). When the
clone is behind, the brief says "config repo: <n> commits behind; pull when ready", and nothing
changes until you pull:

```bash
git -C <clone> pull --ff-only
```

To have each session start fast-forward the clone by itself instead, turn on automatic updates in
`/setup`, which creates `<config dir>/auto-update`. That moves `main` only: a branch checked out in
the clone stays where it is.

## Skill models

Some skills pin a model in the `model:` line of their `SKILL.md` header: `opus` for ask, decide,
done, michael, save, spec, start and sweep; `sonnet` for check, load, park and trap. The rest use
the session's model. To change one, edit its `model:` line (`haiku`, `sonnet`, `opus` or a full
model ID), or delete the line to use the session's model. Such an edit is a local change to the
clone, and blocks its fast-forward updates (above) once an update changes the same file. Keep it
uncommitted: a committed edit makes the clone diverge, and every update then leaves it untouched.
To update, run `git -C <clone> stash`, `git -C <clone> pull --ff-only`, then
`git -C <clone> stash pop`.

## Filing an issue

Issues go on the GitHub repo the clone came from, its `origin`: this repo unless you cloned a fork
of your own. In a session, `/michael` drafts one from whatever folder you are in and files it after
you confirm it; or open one on GitHub yourself. `/michael` then hands the issue to the machine's
config session, the one session that works the clone, when one is named and running. To name it,
write a file of your own, `<config dir>/rules/config-session.md`, with the line `session: <name>`.
Otherwise the issue waits on the tracker.

## Layout

```
CLAUDE.md               the universal rules, linked as ~/.claude/CLAUDE.md
settings.json           the hook wiring that install.sh writes into ~/.claude/settings.json
project.conf.example
install.sh
traps.md                the global traps template: the entry format, no entries
LICENSE
hooks/
  lib.sh                the shared contract: project resolution, project.conf, paths
  env.sh                prints that contract for the skills
  session_start.sh      the one SessionStart hook: update check, pull_main, then the brief
  session_brief.sh      where the current task stands
  pull_main.sh          fast-forwards the working docs where a project sets MACHINES=multi
  block_commands.sh     the command guard (PreToolUse)
  settings_merge.py     composes settings.json for install.sh
  test.sh
githooks/
  pre-commit
skills/
  start, save, load, park, done, sweep, decide, trap (the task cycle),
  check, comment-style, test-style, spec, ask, setup,
  michael (files an issue on the config repo from any folder)
  resolve.sh, setup_refuse.sh, env-lib.sh, read.sh, task.sh, traps.sh, blockers.sh (shared by the skill scripts),
  scratch.sh (a clean scratch folder, or a delete in one, that the command guard lets through),
  test.sh, test-lib.sh
tests/
  install/tests.sh      install.sh in fake homes, run by skills/test.sh
```

## Tests

```bash
cd <clone> && bash hooks/test.sh && bash skills/test.sh
```

`hooks/test.sh` builds throwaway repos in every project shape, with a fixture config dir and a fake
`HOME` for the cases that read one; `skills/test.sh` runs each `skills/<skill>/tests.sh` against the
scripts beside it, and `tests/install/tests.sh`
against `install.sh` in fake homes. Both print a `passed= failed=`
summary and exit 1 on any failure.

## License

MIT; see `LICENSE`.
