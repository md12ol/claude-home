#!/usr/bin/env bash
# Step 4 of /michael: names the machine's config session, the one session that works the
# config repo, from the `session: <name>` line of <config dir>/rules/config-session.md.
#
#     bash session.sh      # from any folder
#
# Prints `session: <name>`, or `NO SESSION: <where to name one>` (exit 1).
set -uo pipefail
# shellcheck source=../env-lib.sh
env_locate=1 env_soft=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
conf="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/rules/config-session.md"
name="$(tr -d '\r' 2>/dev/null <"$conf" | sed -n 's/^session: *//p' | head -n 1)"
name="${name%"${name##*[! ]}"}"
[[ -n "$name" ]] || { echo "NO SESSION: no 'session: <name>' line in $(tool_path "$conf")"; exit 1; }
echo "session: $name"
