#!/usr/bin/env bash
# Runs the comment audit for /comment-style over the files under review, with the project's own rules and audit where it has them.
#
#     bash run.sh [<file>...]      # no files: the code files changed against main, committed or not
#     bash run.sh --staged         # audit.sh --staged: its output and exit status, with no project setup read
#
# Prints the project's local/comment-style.md between `---` lines where it exists, then
# `rules: <path>` (the project's comment_style.md, which wins), a `read first:` line naming it
# with its length and the `<line>: <heading>` index of its sections, or `rules: the comment-style
# skill (no <docs>/comment_style.md)`, then `audit: <path> covers: <extensions>`: the project's
# checks/comment_audit.sh where it exists, its extensions read from a `<file.ext>` in its usage line,
# else audit.sh beside this file, which covers every language. Then per file the command, as
# `$ LC_ALL=C.UTF-8 bash <audit> <file>`, and its output, or `not covered: <file> (<audit> reads
# <extensions> only)`, or `no such file: <file>` for a named file that is not there. With no file
# given and none changed: `no files: ask the user which files`. Exits 0, or 1 after env-lib's
# `NO ENV` line when no env.sh is found.
set -uo pipefail
# Loops read pipes in this shell: under Git Bash a `< <(...)` can read another process's data.
shopt -s lastpipe
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ "${1:-}" != --staged ]] || exec bash "$here/audit.sh" --staged
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
docs="${CLAUDE_DIR:-}"
if [[ -n "$docs" && -f "$docs/local/comment-style.md" ]]; then
    echo "--- local/comment-style.md (wins over this file) ---"; tr -d '\r' <"$docs/local/comment-style.md"
    echo "--- end of local/comment-style.md ---"
fi
rules="$docs/comment_style.md"
if [[ -n "$docs" && -f "$rules" ]]; then
    echo "rules: $(tool_path "$rules") (read it first; it wins over the skill)"
    echo "read first: $(tool_path "$rules"), all $(wc -l <"$rules" | tr -d ' ') lines, with the Read tool, before the output below or any code is judged; each hit quotes the rule it breaks as comment_style.md:<line>"
    echo "sections of comment_style.md:"
    awk '{ sub(/\r$/, "") } /^```/ { fence = !fence; next } !fence && /^##+ / { printf "  %d: %s\n", NR, $0 }' "$rules"
else echo "rules: the comment-style skill (no $(tool_path "${docs:-<docs>}")/comment_style.md)"; fi

# shellcheck source=coverage.sh
. "$here/coverage.sh"
audit_pick "$docs" "$here/audit.sh"
echo "audit: $(tool_path "$AUDIT") covers: ${AUDIT_EXTS:-every language}"

files=("$@") dir=.
if ((${#files[@]} == 0)); then
    top="$(git rev-parse --show-toplevel 2>/dev/null)"
    if [[ -n "$top" ]]; then
        dir="$top"; audit_changed "$top"
        [[ "$AUDIT_BASE" == HEAD ]] || files=(${AUDIT_FILES[@]+"${AUDIT_FILES[@]}"})
    fi
    if ((${#files[@]} == 0)); then echo "no files: ask the user which files"; exit 0; fi
    echo "files: changed against ${AUDIT_BASE:0:10} in $top"
fi
for f in "${files[@]}"; do
    p="$dir/$f"; [[ "$f" != /* && "$f" != [A-Za-z]:* ]] || p="$f"
    [[ -f "$p" ]] || { echo "no such file: $f"; continue; }
    audit_covers "$f" || { audit_not_covered "$f"; continue; }
    echo "\$ LC_ALL=C.UTF-8 bash $(tool_path "$AUDIT") $f"
    audit_one "$dir" "$f"
done
exit 0
