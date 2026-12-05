#!/usr/bin/env bash
# Step 4 of /spec: commits spec.md, work/decisions.md and work/issues/ in the docs repo, never the code repo.
#
#     bash commit.sh '<one line>'      # the subject becomes `Spec: <one line>`
#
# Prints `committed <short sha> Spec: <one line>`, `nothing to commit in <docs>`, or `STOP: <reason>`
# (exit 1) when there is no docs repo, the .claude/ is not its own repo's top level, the commit
# fails, or a file outside those three paths is already staged there (then nothing is staged or
# committed). Stages only those three paths.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
msg="${1:-}"
[[ -n "$msg" ]] || { echo "usage: bash commit.sh '<one line>'"; exit 2; }
# shellcheck source=../env-lib.sh
. "$here/../env-lib.sh"
d="${CLAUDE_DIR:-}"
[[ -n "$d" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
git -C "$d" rev-parse --git-dir >/dev/null 2>&1 || { echo "STOP: $d is not a git repo"; exit 1; }
# A .claude inside the code repo would commit the spec into the code history under `Spec:`.
top="$(git -C "$d" rev-parse --show-toplevel 2>/dev/null)"
[[ "$(cd "$top" 2>/dev/null && pwd -P)" == "$(cd "$d" && pwd -P)" ]] || { echo "STOP: $d is not its own repo (it is inside $top); commit the spec there by hand"; exit 1; }
# The commit takes everything staged, so another change staged here would ride in under `Spec:`.
other="$(git -C "$d" diff --cached --name-only | grep -vE '^(spec\.md|work/decisions\.md|work/issues/[^/]+\.md)$' | paste -sd' ' -)"
[[ -z "$other" ]] || { echo "STOP: already staged in $d: $other; commit or unstage it first"; exit 1; }
for p in spec.md work/decisions.md work/issues; do
    [[ -e "$d/$p" ]] && git -C "$d" add -- "$p"
done
git -C "$d" diff --cached --quiet && { echo "nothing to commit in $d"; exit 0; }
err="$(git -C "$d" commit -q -m "Spec: $msg" 2>&1)" || { echo "STOP: git commit failed: $(tail -n1 <<<"$err")"; exit 1; }
echo "committed $(git -C "$d" rev-parse --short HEAD) Spec: $msg"
