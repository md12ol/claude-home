# Set up a project (from /start step 0)

Reached from a `SETUP: <dir>` line, or from a request to set up a project in a folder it names.
`<skill dir>` below is the folder `/start`'s step 0 named. The set-up never adds a remote, and
never makes a second `.claude/` inside a folder a project above already serves.

**Write gate.** Nothing is created (no folder, no `setup_conf.sh`, no `setup_commit.sh`) until
step 2's offer, and for a full set-up step 5's interview, are answered: by the panel, in text, or
up front in the request. Even then, an `ASK:` line, merging a root `CLAUDE.md`, files that were
already untracked and an unset git user are still asked unless the request answers them.

## 1. Inspect the target

The target is the folder the request names (a relative path is from the cwd; `.` and `..` too),
else the `SETUP:` folder.

```bash
bash "<skill dir>/setup_inspect.sh" "<target>"
```

It changes nothing. A `STOP:` line ends the set-up: report it. An `ASK:` line is asked before going
on, as is code in a target the user called a new project. From here on use the printed `target=`.

The target is **new** when `exists=no`, or its `entries:` list holds nothing but `.claude`; any
other entry makes it a **retrofit**, with git or without. The `ASK:` for a `.claude` with content
decides what the commit takes from it: in a `.claude` that is already a repo, only the files the
set-up writes are committed.

`family=yes (under <root>; rules.md: ...)`: the target sits directly under a family root, a
`.claude/` with `project.conf` and no `work/`. A full set-up joins that family: its `CLAUDE.md`
imports `@rules.md` when the root holds one (`rules.md: yes`), the switches keep their defaults
(`ISSUES=required`, local issue files, `MERGE=local`), and the family root's own `CLAUDE.md` says
what a new member needs before its first session. `family=no`: the project gets the shape the
set-up settles and no `@rules.md`.

## 2. Offer

One `AskUserQuestion`: set up a project at `<target>`? It says that a `project.conf` turns on the
guard that refuses Claude's commits on `main` in the code repo (`BLOCK_MAIN=no` turns it off), so
work goes on task branches. It also says what the `ASK:` lines found: with `git: none`, the set-up
makes the code folder a git repo unless the user declines, since a task starts with a branch; with
the code repo tracking files in `.claude/`, those stay in the code repo, and `/save` then commits
nothing, leaving the docs for the user to commit with the code. The options, the recommended one
first:

- **Full**: an interview for the project's rules, commands and shape, which also writes
  `CLAUDE.md` and `commands.conf` and commits the code repo's side. Recommended in a family, the
  only way to join it. Steps 4 to 8.
- **Quick**: `project.conf` with `ISSUES=optional`, `work/`, `.claude/` as a git repo of its own,
  and a `.claude/` line in the code folder's `.gitignore`. Recommended outside a family, and for
  someone new to these skills; in a family it makes a project that does not join it. Step 3.
- **Not now**: end the turn with the `STOP` line.

Outside a family, Quick goes first. A request that already says which (a quick set-up, or the
interview) has answered it.

## 3. Quick set-up

For a new target, `mkdir -p "<target>"` first. Unless the code repo tracks files in `.claude/`,
append `.claude/` to `<target>/.gitignore` on a line of its own (a newline first when the file
does not end in one; create it if missing; never rewrite it). Append to `<target>/.claude/.gitignore`
each of `settings.local.json` and `__pycache__/` it lacks; never rewrite it. Then:

```bash
CHOSE='a quick set-up: ISSUES=optional, every other key its default' WHY='the least /start needs; the interview can follow' REJECTED='the full interview' AFFECTS='.claude/project.conf, .claude/work/' bash "<skill dir>/setup_conf.sh" "<target>" ISSUES=optional
```

The commit follows the `git:` line:

- `git: root of its own repo`: `setup_commit.sh docs "<target>"`. It commits only in `.claude/`;
  the code folder's `.gitignore` line stays uncommitted for the user, since the guard now refuses a
  commit on `main`.
- `git: none`: `setup_commit.sh new "<target>"` for a new target, else `setup_commit.sh retrofit
  "<target>" .gitignore` after listing the files its import commit takes (step 8); `docs` only when
  the user declined a code repo.
- The code repo tracks files in `.claude/`: no commit and no nested repo; the new files stay for
  the user, or a first task branch, to commit in the code repo. `NEST=yes` before `setup_commit.sh`
  makes the nested repo anyway, only on the user's explicit choice.

```bash
bash "<skill dir>/setup_commit.sh" <docs|new|retrofit> "<target>" <.gitignore, for retrofit>
```

Go to step 9.

## 4. Read the code

For a retrofit, read the code, `CONTRIBUTING.md`, `.editorconfig`, linter configs, and any
`AGENTS.md`. Adopt the rules they document, in their wording. Report what you found before asking.

## 5. Interview

One `AskUserQuestion` call, at most four questions, each led by your best guess:

1. What is the project, and what is it for? Unless `manifest:` names the type, this question also
   asks it: Rust, Python, or other.
2. Which of the commands you found (build, test, run, deploy) may Claude run, and which does the
   user always run? Name the actual commands.
3. Which conventions should it follow?
4. Is there anything not to change without asking?

Outside a family, or when the user wants a different shape, the only other call settles the
`project.conf` switches, each led by its default: `ISSUES=required|optional`, `TRACKER_CLI` and
`TRACKER_REPO`, `MERGE=local|pr`, `PEOPLE=solo|shared`, `BLOCK_MAIN=yes|no`, with the choices
`setup_inspect.sh` printed. Take `TEST_CMD`, `BUILD_CMD`, `LINT_CMD` and `FMT_CMD` (check mode
only) from the manifest; ask only if it does not say. Never write a rule the user did not agree to.

## 6. Scaffold the code and `.gitignore`

For a new project, first create the target folder (`mkdir -p "<target>"`): every later step runs
in it, and `setup_conf.sh` and `setup_commit.sh` stop on a missing one. The scaffold only when
there is no manifest, run inside the target:

- Rust: `cargo init --vcs none` (`--lib` for a library).
- Python: `pyproject.toml` (name, version, `requires-python`), `<pkg>/__init__.py`, and
  `tests/__init__.py`. The flat layout lets `python -m unittest` import the package from the root.
- Other: only what the user names.

`.gitignore`: append to an existing file, each entry on a line of its own; never rewrite it. When
the code repo tracks files in `.claude/`, leave out `.claude/` and keep the docs in the code repo,
as step 3 says, unless the user chooses otherwise.

- Always: `.claude/`, `/CLAUDE.md`, `.idea/`, `.vscode/`, `*.code-workspace`, `settings.local.json`
- Rust: `target/`, `**/target/`
- Python: `__pycache__/`, `.venv/`, `*.egg-info/`, `.pytest_cache/`
- Node: `node_modules/`, `dist/`

## 7. The project's `.claude/`

**`project.conf` and `work/`**: `setup_conf.sh` writes the config repo's `project.conf.example`
with only the keys the interview settled set, and all of `work/`: `traps.md`, `decisions.md` with
a first entry recording the project type and setup choices, `issues/` with `TRACKER_CLI=none`, and,
with `PEOPLE=shared`, `owners.txt` from `OWNERS`, one `<email> <dir> <display name>` line per
address.

```bash
CHOSE='<type and setup choices>' WHY='<why>' REJECTED='<what was not chosen>' AFFECTS='<files>' OWNERS='<owner lines, only with PEOPLE=shared>' bash "<skill dir>/setup_conf.sh" "<target>" KEY=value ...
```

One `KEY=value` argument per settled key (quote a value with spaces). Show the `set:` lines and the
keys it prints. `STOP:` writes nothing: a value with a double quote is edited by hand after a run
without it; a refused entry is rewritten as the printed line says and the call run again.

**`CLAUDE.md`** (`.claude/CLAUDE.md`): in a family whose root holds `rules.md`, its first line is
`@rules.md`, its only import.
Below that, write what step 4 found in the code and the interview settled, in the user's words,
with no filler or placeholders. Never run `/init`.

- Retrofit with a root `CLAUDE.md`: ask, merge it in, and delete the root file; if the project repo
  tracks it, pass `CLAUDE.md` to step 8's `setup_commit.sh` with the other files, which commits its
  removal. Never `git rm --cached` it: `setup_commit.sh` stops on staged changes.

**`commands.conf`** holds the command boundary: `BLOCK` for commands only the user runs, `WARN` for
ones to confirm first. Commands Claude may run need no line.

```
BLOCK (^|[[:space:]])cargo[[:space:]]+run
WARN  (^|[[:space:]])docker[[:space:]]
```

**`.gitignore`** in `.claude/`: append each of `settings.local.json` and `__pycache__/` it lacks;
never rewrite it.

No `settings.json`: the global one carries the hooks and attribution.

## 8. Commit

Show the user `git -C "<target>" status --short` (or the file list, for a new folder) first.
A new project:

```bash
bash "<skill dir>/setup_commit.sh" new "<target>"
```

A retrofit never re-inits the code repo. Ask about files that were already untracked, and commit
none of them until the user says to. Only the files the set-up wrote are committed, by name, on a
`setup` branch merged with `--no-ff`. A retrofit of a folder with no git first makes the repo and
an `Import existing files` commit of everything else in the folder that `.gitignore` does not
ignore: list those files, and run the block only once the user agrees they all go in. `new`,
`docs`, and a retrofit with no git, stop until `.gitignore` has its `.claude/` line (step 6). A
repo with no commit yet, with a `setup` branch left from an earlier run, or tracking files in
`.claude/`, stops before any change: report the line; the user commits, deletes or chooses first.

```bash
bash "<skill dir>/setup_commit.sh" retrofit "<target>" .gitignore <the other files the set-up wrote>
```

## 9. Report, then go on

Quote the `committed`, `merged` and `STOP:` lines. If `git user:` says `unset`, ask; never set
them globally. Show the tree and the `project.conf` keys that differ from the defaults, and state
any assumptions.

In a family, tell the user what the family root's `CLAUDE.md` says a new member needs, and that no
session should start in the project before its `rules.md` is there: until then `@rules.md` names a
file that is not there. Then suggest `/spec` (the user's to type): with `ISSUES=required` it runs
before any task, with `ISSUES=optional` it is worth running when the project has no spec yet.

When the target is the session's folder, run step 0 again and go on with step 1 in this turn.
Otherwise stop: the first task is planned in a session started in `<target>`.
