#!/usr/bin/env bash
# TRACKER_CLI=none: prints the highest issue number in $CLAUDE_DIR/work/issues/ (nothing when the
# directory is empty or missing); the new issue takes one more.
#
#     bash "${CLAUDE_SKILL_DIR}/issue_number.sh"      # from the project
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
ls "$CLAUDE_DIR/work/issues" 2>/dev/null | sed -n 's/^\([0-9][0-9]*\)-.*/\1/p' | sort -n | tail -1
exit 0
