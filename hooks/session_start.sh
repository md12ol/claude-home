#!/usr/bin/env bash
# The one SessionStart hook: the config repo pull or notice, pull_main (MACHINES=multi only), then
# session_brief, in that order.
# Hooks for one event run in parallel, so the order lives here rather than in settings.json.
#
#     cd <project> && bash session_start.sh
#
# A failed or slow pull never costs the brief: pull_main is bounded and its failure ignored here, never
# with `|| true` on the settings.json command.

set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

# A healthy fetch takes a second or two; past 8 s the remote is hung or unreachable, and the session
# start waits on it. PULL_SECS raises the limit for hooks/test.sh: on a loaded machine its local
# fixture pulls pass 8 s.
to=(); command -v timeout >/dev/null 2>&1 && to=(timeout "${PULL_SECS:-8}")
# The config repo first, in every session, project or not: promoted traps and hook fixes arrive, or
# are announced, before the brief. Main only, ff-only where an update switch is on (pull_main.sh),
# silent when nothing changed.
cfg="$(config_dir)" && "${to[@]}" bash "$here/pull_main.sh" --config "$cfg" </dev/null 2>/dev/null || true

claude_resolve "$PWD" || { lite_brief; exit 0; }
skip_if_project_hook "session_start.sh" "$PWD"
load_conf

if is_multi_machine; then
    "${to[@]}" bash "$here/pull_main.sh" </dev/null 2>/dev/null || true
fi
bash "$here/session_brief.sh" </dev/null
exit 0
