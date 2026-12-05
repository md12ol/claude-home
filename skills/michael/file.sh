#!/usr/bin/env bash
# Step 3 of /michael: files the issue on the config repo, its body read from stdin.
#
#     TITLE='<title>' bash file.sh <<'EOF'
#     <body>
#     EOF
#
# Prints `filed: <url>`. `STOP: <reason>` (exit 1), nothing filed, for an empty title or body, a
# repo.sh STOP, or a refused `gh issue create`.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -n "${TITLE:-}" ]] || { echo "STOP: no TITLE; nothing filed"; exit 1; }
out="$(SEARCH='' bash "$here/repo.sh")" || { echo "$out"; exit 1; }
repo="$(sed -n '1s/^repo=\([^ ]*\) .*/\1/p' <<<"$out")"
body="$(mktemp)"
trap 'rm -f "$body"' EXIT
cat >"$body"
grep -q '[^[:space:]]' "$body" || { echo "STOP: empty body; nothing filed"; exit 1; }
res="$(gh issue create -R "$repo" --title "$TITLE" --body-file "$body" 2>&1)" \
    || { echo "STOP: gh issue create failed: $(tail -1 <<<"$res")"; exit 1; }
echo "filed: $(tail -1 <<<"$res" | tr -d '\r')"
