---
name: setup
description: "Sets up this machine: updates, settings, private folder, worktree root, and optional parts where their skills exist. Use on first run or when a skill says run /setup."
---

# Setup

Asks what to set up and writes the answers into the config dir (`${CLAUDE_CONFIG_DIR:-$HOME/.claude}`):
the `auto-update` marker, `worktrees-root` (the machine's worktree root, whose folder it also makes)
and `setup-settings.json`, the user's layer of settings that `install.sh --settings` merges into the
live `settings.json`; and, outside it, the `private/` folder of the config clone. It never edits
`settings.json` and never runs `install.sh`: that is the user's one command at the end. Every
question is asked with `AskUserQuestion`, as `CLAUDE.md` (Writing) says, and every panel's first
option is "Leave as it is (Recommended)". Answers given up front (`Answers:` lines, or the same
answers in prose) are taken and not asked again. Rerun it at any time: it starts from what the
files hold and changes only what the user changes.

Where their skills exist it also writes, in the config dir, the `desk:` line of
`rules/research-desk.md` and `email-style.md`; and, outside it, the browser rule line of the desk
folder's own `rules.md`. The Research Desk parts (the `desk` and `desk:` lines, the
`desk-existing`, `desk-new`, `fetch` and `push` panels, `DESK` and `DESK_FETCH`) exist only where
the config dir's `skills/research-desk/` exists, and the email style parts (its line, the `style`
and `style-file` panels, `STYLE_FROM`) only where the config dir's `skills/email-draft/` exists.
Without that folder `state.sh` prints none of its lines, `panels.sh` neither asks nor accepts its
names, `apply.sh` refuses its variables, and every step below leaves it out.

Run from another skill's "not set up" line (`NO DESK: ... run /setup`) with the user's yes, ask only
about that part, then offer the rest in one line.

The panels are fixed text that `panels.sh` prints with the current values filled in. Each
`panel <i> of <n>: ...` line is followed by one JSON object: pass that object to `AskUserQuestion`
as printed, one call per panel, in the order printed, with no question, header, option or
description reworded, added or reordered. A question answered up front is not asked: leave its name
off the command line; where one name prints several questions (`style`, a settings group), drop the
answered question from its panel and change nothing else. A panel whose questions were all answered
is not passed, and with no name left the script is not run for that step. `NOT A PANEL:
<why>` means a name on the command line was wrong: fix it and run it again. If the `panels.sh` call
itself is refused, compose the panels yourself from the tables of this skill: one question per
entry of the Question column (per key in step 4), its answers the labels of its rows with "Leave as
it is (Recommended)" first, and the current value from step 1 in the question. Left to you: a value
the user types as Other, the email style file written from the answers, and which panel comes next.

## 1. State

```bash
bash "${CLAUDE_SKILL_DIR}/state.sh"
```

It prints the config dir, the `desk:` line (or `desk: none`), any `RD_DESK`, the desk's browser
rule as `desk fetch: direct`, `landing` or `neither line /setup writes` (where the desk has a
`rules.md`), the email style file
(`found` or `missing`), automatic updates (`on` or `off`), `setup settings:` with one `<key>=<value>` line per key it holds, `private
folder:` (`none`, or the folder with the parts it holds and the ones missing), `worktree root:`
(the saved folder, or `beside each checkout`, with `not used` where the saved line is no absolute
or `~/` path), and the
`install:` command (with `CLAUDE_CONFIG_DIR` in front when the config dir is not `~/.claude`).
`panels.sh` reads the same state and names each current value in the sentence of its question
("now: ...").

## 2. What to set up

```bash
bash "${CLAUDE_SKILL_DIR}/panels.sh" what <names of the questions to ask, or nothing for all of them>
```

Six questions in two panels, named `desk`, `style`, `updates`, `settings`, `private` and
`worktrees` (`desk` and `style` only where their folders are; at most four to a panel). Each
answer is a variable of step 5 or a panel of a later step:

| Question | Answer | It is |
|---|---|---|
| any | Leave as it is (Recommended) | nothing: its variable is left out of step 5 |
| Desk | Use an existing desk folder | step 3: `desk-existing fetch` |
| Desk | Make a new desk folder | step 3: `desk-new fetch` |
| Desk | Stop naming one here | `DESK='none'` |
| Email style | Write one from a few answers | step 3: `style` |
| Email style | Copy a file you have | step 3: `style-file` |
| Updates | Turn on | `AUTO_UPDATE='on'` |
| Updates | Turn off | `AUTO_UPDATE='off'` |
| Settings | Go through each group | step 4: `all` |
| Settings | Other, naming groups | step 4: those groups |
| Private dir | Create it | `PRIVATE='create'` |
| Worktrees | Beside each checkout | `WT_ROOT='default'` |
| Worktrees | `~/worktrees` | `WT_ROOT='~/worktrees'` |
| Worktrees | Other, a folder | `WT_ROOT='<that folder>'` |

## 3. The values

```bash
bash "${CLAUDE_SKILL_DIR}/panels.sh" values <names>
```

Only the names the answers above need: `desk-existing` or `desk-new` when the user has not given
the desk's path (the script finds the likely folders on the machine; any other path is typed as
Other), `fetch` for an existing or a new desk (the browser rule, a line of the desk's own
`rules.md`), `style` for a style written from answers (tone, greeting, sign-off), `style-file` for
a file the user has, when its path was not given (the script finds the likely files).

| Question | Answer | It is |
|---|---|---|
| any | Leave as it is (Recommended) | nothing: its variable is left out, no desk is made, the style file gets no rule on that point |
| Desk folder | a folder, or Other with a path | `DESK='<folder>'`, an existing desk |
| Desk folder | Make a new desk folder instead | this step again: `desk-new` |
| New desk | a folder, or Other with a path | the `<folder>` of `init.sh` below, then `DESK` |
| Desk browser | Direct to the PDF | `DESK_FETCH='direct'` |
| Desk browser | Landing pages only | `DESK_FETCH='landing'` |
| Tone, Greeting, Sign-off | an option, or Other | one rule of the style file |
| Style file | a file, or Other with a path | `STYLE_FROM='<file>'` |
| Style file | Write one from a few answers instead | this step again: `style` |

For a style written from answers, write the file from the answers with the Write tool, in this
session's scratchpad, as a short list of rules in plain words; it is `STYLE_FROM` below.

For a new desk, make it first:

```bash
bash "${CLAUDE_SKILL_DIR}/../research-desk/init.sh" '<folder>'
```

`NOT MADE: <why>` (a folder that already holds a desk, or is not empty): report it and ask again for
the folder, or take it as an existing desk if it holds one. On `made:`, give the user its two
`allow:` lines with the file they go in; adding them is the user's step. Then one question, the
panel the block below prints: whether
the desk pushes after each commit (leave as it is: commit only; push, once a remote is set up). On
"Push after each commit", replace the line `- Commit after every request, without asking; do not push.` in the new
desk's `rules.md` with the line the comment under it shows, with the Edit tool. The folder is `DESK`
below.

```bash
bash "${CLAUDE_SKILL_DIR}/panels.sh" push
```

## 4. Settings, four keys to a panel

```bash
bash "${CLAUDE_SKILL_DIR}/panels.sh" settings <all, or the names of the chosen groups>
```

Only the groups chosen in step 2, their keys in the table's order. Each key is one question: "Leave as it is (Recommended)", the
values of the table, and "Claude Code's default" (written as `null`, which removes the key from the live
file at the merge); any other value is typed as Other. The permission mode and `cleanupPeriodDays`
have three values each, so their default is `default` typed as Other. Never suggest a value as better than another.

| Group | Its name for `panels.sh` | Keys | Values to offer |
|---|---|---|---|
| Attribution | `attribution` | `attribution` | none: `{"commit":"","pr":"","sessionUrl":false}` |
| Permission mode | `permission` | `permissions.defaultMode` | `acceptEdits`, `plan`, `auto` |
| Model and output style | `model` | `model`, `outputStyle` | `opus`, `sonnet`; `Explanatory`, `Learning` |
| Notifications | `notifications` | `inputNeededNotifEnabled`, `agentPushNotifEnabled` | `true`, `false` |
| Housekeeping | `housekeeping` | `cleanupPeriodDays`, `autoCompactEnabled`, `autoUpdatesChannel` | `60`, `90`, `36500` (kept for good); `false`; `latest`, `stable` |
| Appearance | `appearance` | `theme`, `tui` | `dark`, `light`; `fullscreen` |
| Remote Control | `remote` | `remoteControlAtStartup` | `true` |

Each question opens with its key in backticks, and each answer is that key's line:

| Answer | Its line |
|---|---|
| Leave as it is (Recommended) | none |
| a value (`dark`, `60`, `true`, `acceptEdits`) | `<key>=<the label>` |
| `none`, for `attribution` | `attribution={"commit":"","pr":"","sessionUrl":false}` |
| Claude Code's default, or Other with `default` | `<key>=null` |
| Other with any other value | `<key>=<the value typed>` |

Collect each chosen key as one `<key>=<value>` line: the value as JSON (`true`, `90`, `null`,
`"light"`, an object); a bare word is read as a string. `hooks` and `permissions.allow` are never
a choice here.

## 5. Write

One call with only the answers that change something; leave the others out of the line:

```bash
DESK='<folder, or none>' DESK_FETCH='<direct or landing>' AUTO_UPDATE='<on or off>' STYLE_FROM='<file>' SETTINGS='<key>=<value> lines' PRIVATE='create' WT_ROOT='<folder, or default>' bash "${CLAUDE_SKILL_DIR}/apply.sh"
```

It checks every answer before it writes: `NOT WRITTEN: <why>` with nothing after it means nothing
was written; fix that answer and run it again. `NOT WRITTEN: DESK_FETCH: ... holds neither fetch
line` means the desk's `rules.md` words its browser rule another way: run again without
`DESK_FETCH` and tell the user to change that rule in the file by hand. Otherwise each file gets `unchanged:`, or `wrote:`
with the whole new content between `--- begin` and `--- end`, or `removed:` for the marker and for
`worktrees-root`; a folder it makes gets a `wrote:` line whose path ends in `/`, with no block.
`PRIVATE` never writes over a part that is already there, and `WT_ROOT` makes the folder and then
saves it. Show the
user each `wrote:` and `removed:` line with its block, and each `note:` line.

Where a write is refused, by the permission mode, the user or the file system (a `NOT WRITTEN:
<file>:` or `NOT REMOVED:` line), the user saves it instead: print the file's path and its block for
them to save. If the call itself is refused, run it once more with `DRY_RUN=1` in front, which
writes nothing and prints the same blocks under `would write:`; if that is refused too, print the
lines yourself from the answers, each with the path it goes in: the `desk: <folder>` line, the browser rule line (the line of the
desk's `rules.md` or the commented one under it), the style file to copy as `email-style.md`, the
marker path, the worktree folder to make and then that folder as the one line
of `worktrees-root`, and the
`setup-settings.json` the `setup settings:` lines of step 1 make with the new keys laid over them.
For `PRIVATE`, each part of `private/` that step 1 names as missing: `settings.json` holding `{}`;
`traps.md` as a copy of the config dir's `traps.local.md` where there is one (without one, `/trap`
makes the file at its first global entry); `test-notes.md` holding the line `# Test notes`, an
empty line and the line `The incident behind each test check tagged bit: a "## " heading with the path of each test file, under it a "### " heading with the name of each check, under that the incidents, one per line.`; and `rules/`
holding an empty `.gitkeep`.

## 6. The one command

When `setup-settings.json` was written (or is for the user to save), end with the `install:` line of
step 1, for the user to run in bash (Git Bash on Windows) as printed; it merges the choices into the live `settings.json`
and keeps the previous file as `settings.json.pre-global`, or, where install seeded that file itself
(`settings.json.seeded` beside it holds the seed's checksum), keeps no copy of an unchanged seed and
a changed one as `settings.json.pre-merge`. Never run it. When no setting
changed, say no command is needed. Report what was written, what the user saves by hand, and what
was left as it was.
