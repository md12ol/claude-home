# Traps

Global traps: short entries on how Claude Code, the shell, the operating system, git and the hosts
behave on every machine and in every project, each about something that bit once and will bite
again. A trap that depends on one project's code or tools stays in that project's
`.claude/work/traps.md`.

The list is yours to fill. Your own entries go to the private traps file, which every session reads
with this one as one list: `traps.local.md` in the config dir, or `private/traps.md` where the
clone has a `private/` folder. `/trap global` and `/trap promote` write there; run the reproducer
before recording one. Generic entries may arrive in this file with updates, so leave it as it
came: an edit of your own, or a global `/trap retire` of one of its entries, stands in the way of
the next update until it is restored.

`Applies:` names the systems an entry bites on: `all`, or some of `windows linux macos`. A session
reads the entries whose list holds `all` or its own OS. The entry below shows the format and is
never read as a trap.

### <the mistake it prevents>
- Applies: all
- Bites when:
- Instead:
- Why:
- Added: <YYYY-MM-DD> - <slug, or "from <project>">
