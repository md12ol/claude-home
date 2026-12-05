---
name: michael
description: "Files an issue on the global Claude setup repo (skills, hooks, rules, settings) from any folder. Use when a global skill or hook needs a fix later."
model: opus
---

# /michael

For a problem with the global setup itself: a skill, hook, agent, rule, trap or `settings.json` of
the config repo, met in any project. A bug in the current project's own code is not one: it
goes to that project's tracker (`/save` step 5, `/start`). The issue is filed on the repo the config
dir's `skills` link leads to, whatever folder the session is in.

## 1. Repo and duplicates

`SEARCH` is two to four distinctive words of the problem, such as a skill name and a symptom.

```bash
SEARCH='<words>' bash "${CLAUDE_SKILL_DIR}/repo.sh"
```

A `STOP:` line is reported as printed and ends the turn. Otherwise `repo=<owner/name> dir=<path>`
names the target and the checkout, `visibility=public`, `private` or `unknown` says who can read
its issues (step 2), and each `open #<n>: <title>` line is an open issue that matches. When one
already covers the problem, say so and offer a comment on it instead
(`gh issue comment <n> -R <repo>`, on the user's yes); file nothing new.

## 2. Draft

Read the code the problem is in under `dir=` (the skill's `SKILL.md` or script, the hook) and cite
it as `path:line` relative to that checkout, so the issue can be worked from the repo alone. Never
guess a cause: an unknown one is `Unknown: needs <what would decide it>`.

- `visibility=private`: also note which project and folder it showed in, and how: the command and
  its output line.
- `visibility=public` or `unknown`: anyone may read the issue. Cite only the config repo's own
  files, and leave out the user's project names, folders, commands and file contents; say how it
  shows in the config repo's terms.

The body follows the issue format of `/start` step 1, without its heading and status line, which
the tracker keeps:

```markdown
**Problem:** <what is wrong or missing, where (`path:line`), how it shows, and what it costs>

**Solution:** <what to do, or `Unknown: needs <what would decide it>`>

Done when: <the observable that settles it>
```

Show the title and body and ask with `AskUserQuestion`: file it, change it, or drop it. Nothing is
filed without the user's yes. On `public` or `unknown` the question says plainly that the issue
will be public. The file option says it also hands the issue to the machine's config session
(step 4), so that yes approves that one message.

## 3. File

On the yes, with the title and the body as shown:

```bash
TITLE='<title>' bash "${CLAUDE_SKILL_DIR}/file.sh" <<'EOF'
<body>
EOF
```

Quote the title with single quotes (write `'` as `'\''`). `filed: <url>` is the result; a `STOP:`
line is reported as printed, and nothing was filed.

## 4. Hand it over

The machine's config session works the config repo's issues. Any other session that files one never
edits the config repo's checkout, switches its branch or starts the issue's work, and asks its user
nothing more about the issue.

```bash
bash "${CLAUDE_SKILL_DIR}/session.sh"
```

When this session is the one `session:` names, or runs under step 1's `dir=`, send nothing.
Otherwise, with `session: <name>` and that session listed by `ListAgents`, send it one message with
`SendMessage`: first a self-contained sentence with the issue's link and what it is about, then that
this session leaves the issue to it. In auto permission mode a message to another session is
refused unless the user approved that very message, which is why step 2's yes names the hand-over.
With `NO SESSION:`, the session not listed, or the send refused, say so in one line; never retry by
another route. Report the issue's link, and that it was handed to `<name>` when it was, and go back
to the task that was interrupted.
