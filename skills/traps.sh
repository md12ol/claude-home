#!/usr/bin/env bash
# The global traps that apply on this machine; read.sh prints these lines under `== global traps`.
# The public traps.md and the private file are one list (lib.sh, global_traps_scan). Prints `no
# global traps file` when neither exists, else `global: <n> entries; applying on <os>:`, one `###
# <title>` line per entry whose Applies: list holds `all` or this OS, then `applying: <n>`, so the
# count is quoted, not counted by eye.
#
#     bash traps.sh      # from the project
set -uo pipefail
# shellcheck source=env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/env-lib.sh"
# lib_path comes from env-lib.sh, which shellcheck does not follow here.
# shellcheck source=../hooks/lib.sh disable=SC2154
. "$lib_path"
if ! global_traps_scan || ((${#GT_FILES[@]} == 0)); then echo "no global traps file"; else
    echo "global: ${#GT_TITLE[@]} entries; applying on $OS:"
    n=0
    for i in "${!GT_TITLE[@]}"; do ((GT_HERE[i])) && { echo "${GT_TITLE[i]}"; n=$((n + 1)); }; done
    echo "applying: $n"
fi
exit 0
