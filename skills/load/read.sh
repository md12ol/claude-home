#!/usr/bin/env bash
# Step 2 of /load: ../read.sh's pull line (MACHINES=multi with a docs origin), then the unpark of
# SLUG when it is set (unpark.sh; its STOP or failure line ends the call there), then ../read.sh's
# sections. The pull comes first so an unpark commit lands on another machine's last push; after
# a failed pull it prints `UNPARK FAILED: ...`, unparks nothing and exits 1.
#
#     SLUG='<slug>' bash "${CLAUDE_SKILL_DIR}/read.sh"      # from the project; an empty SLUG unparks nothing
set -uo pipefail
here="$(dirname "${BASH_SOURCE[0]}")"
pull="$(bash "$here/../read.sh" pull)"; rc=$?
[[ -z "$pull" ]] || echo "$pull"
(( rc == 0 )) || exit 1
if [[ -n "${SLUG:-}" ]]; then
    if [[ "$pull" == "pull: failed"* ]]; then
        echo "UNPARK FAILED: $SLUG stays parked: the docs pull failed, so another machine's last push may be missing here"
        exit 1
    fi
    bash "$here/unpark.sh" || exit 1
fi
READ_PULLED=1 exec bash "$here/../read.sh" load
