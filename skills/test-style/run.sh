#!/usr/bin/env bash
# Runs the test-style audit over the test files under review.
#
#     bash run.sh [<file>...]      # no files: the tests.sh, test.sh and *_tests.sh changed against main, committed or not
#
# Prints the project's local/test-style.md between `---` lines where it exists, then the command it
# ran as `$ bash <audit> <files>` and the audit's output, or `no files: name them, or pass the test
# files touched this session`. Exits 0.
set -uo pipefail
# Loops read pipes in this shell: under Git Bash a `< <(...)` can read another process's data.
shopt -s lastpipe
audit="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/audit.sh"
# shellcheck source=../env-lib.sh
env_soft=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
if [[ -n "${CLAUDE_DIR:-}" && -f "$CLAUDE_DIR/local/test-style.md" ]]; then
    echo "--- local/test-style.md (wins over this file) ---"; tr -d '\r' <"$CLAUDE_DIR/local/test-style.md"
    echo "--- end of local/test-style.md ---"
fi
files=("$@")
if ((${#files[@]} == 0)); then
    mb=""
    for ref in origin/HEAD origin/main main master; do mb="$(git merge-base HEAD "$ref" 2>/dev/null)" && break; done
    top="$(git rev-parse --show-toplevel 2>/dev/null)"
    if [[ -n "$mb" && -n "$top" ]]; then
        cd "$top" || exit 1
        { git diff --name-only --diff-filter=d "$mb"; git ls-files --others --exclude-standard; } | sort -u |
            while IFS= read -r f; do [[ -f "$f" && "${f##*/}" =~ ^(tests?|.*_tests?)\.sh$ ]] && files+=("$f"); done
    fi
    if ((${#files[@]} == 0)); then echo "no files: name them, or pass the test files touched this session"; exit 0; fi
    echo "files: changed against ${mb:0:10} in $top"
fi
echo "\$ bash $(tool_path "$audit") ${files[*]}"
bash "$audit" "${files[@]}"
exit 0
