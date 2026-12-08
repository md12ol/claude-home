#!/usr/bin/env bash
# Step 1 of /michael: names the config repo the config dir's skills link leads to, says whether
# it is public, and lists its open issues matching SEARCH.
#
#     SEARCH='<words>' bash repo.sh      # from any folder
#
# Prints `repo=<owner/name> dir=<checkout>`, then `visibility=public|private|unknown` (unknown when
# gh fails or answers anything else), then one `open #<n>: <title>` line per match (at most 10), or
# `open: none matching`. `STOP: <reason>` (exit 1) when there is no checkout, no GitHub origin, or
# the issue search fails.
set -uo pipefail
# shellcheck source=../env-lib.sh
env_soft=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
dir="${CLAUDE_REPO:-}"
[[ -n "$dir" ]] || { echo "STOP: no config repo checkout behind ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills"; exit 1; }
url="$(git -C "$dir" remote get-url origin 2>/dev/null | tr -d '\r')"
repo="$(sed -nE 's#^(https://github\.com/|git@github\.com:|ssh://git@github\.com/)([^/]+/[^/]+)$#\2#p' <<<"${url%/}")"
repo="${repo%.git}"
[[ -n "$repo" ]] || { echo "STOP: $(tool_path "$dir") has no GitHub origin (${url:-none})"; exit 1; }
echo "repo=$repo dir=$(tool_path "$dir")"
case "$(gh repo view "$repo" --json visibility -q .visibility 2>/dev/null | tr -d '\r')" in
    PUBLIC) echo "visibility=public" ;;
    PRIVATE) echo "visibility=private" ;;
    *) echo "visibility=unknown" ;;
esac
[[ -n "${SEARCH:-}" ]] || exit 0
hits="$(gh issue list -R "$repo" --state open --search "$SEARCH" --limit 10 --json number,title -q '.[] | "open #\(.number): \(.title)"' 2>&1)" \
    || { echo "STOP: gh issue list failed: $(tail -1 <<<"$hits")"; exit 1; }
[[ -n "$hits" ]] && printf '%s\n' "$hits" | tr -d '\r' || echo "open: none matching"
