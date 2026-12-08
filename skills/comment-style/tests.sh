#!/usr/bin/env bash
# Tests for comment-style/run.sh and audit.sh: the project's rules and audit, and what the audit flags. Run through skills/test.sh.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
A="$ROOT_DIR/skills/comment-style/audit.sh"

# A project audit with `<file.rs>` in its usage line covers .rs only, and the project's rules win.
P="$TMP/proj"; proj "$P" 'PEOPLE="solo"'
cd "$P" || exit 1
printf 'x = 1\n' > changed.py; printf '// new\n' > untracked.rs
mkdir -p "$P/.claude/checks"
printf '#!/usr/bin/env bash\nfile="${1:?usage: comment_audit.sh <file.rs>}"\necho "project audit: $file locale=$LC_ALL"\n' > "$P/.claude/checks/comment_audit.sh"
printf '# Comment style\r\n\r\n## 1. The test\r\n```\r\n## not a heading\r\n```\r\n### A rule\r\n' > "$P/.claude/comment_style.md"
mkdir -p "$P/.claude/local"; printf 'Doc comments in Rust are kept.\r\n' > "$P/.claude/local/comment-style.md"
out="$(bash "$ROOT_DIR/skills/comment-style/run.sh" "$TT/proj/untracked.rs" changed.py 2>&1)"
rm -r "$P/.claude/local"
# guards: a project's local/comment-style.md never reaches the session (contract: CLAUDE.md, an
# addendum is read before the first step; platform: CRLF); or the project's rules are never read, or named at a /tmp path the Read tool cannot open (bit; platform: Git Bash /tmp)
check "the addendum comes first, without CRs; then the project's rules, to be read whole before anything is judged" \
    "--- local/comment-style.md (wins over this file) ---|Doc comments in Rust are kept.|--- end of local/comment-style.md ---|rules: $TT/proj/.claude/comment_style.md (read it first; it wins over the skill)|read first: $TT/proj/.claude/comment_style.md, all 7 lines, with the Read tool, before the output below or any code is judged; each hit quotes the rule it breaks as comment_style.md:<line>" \
    "$(head -n 5 <<<"$out" | paste -sd'|')"
# guards: a CR from a CRLF rules file leaks into the section index, or a heading inside a fence is listed (platform: CRLF);
# the lines are cut out with head and tail, which keep a CR that Git Bash's sed drops
check "its section index: line numbers, no CR, nothing inside a fence" "sections of comment_style.md:|  3: ## 1. The test|  7: ### A rule" "$(head -n 8 <<<"$out" | tail -n 3 | paste -sd'|')"
# guards: the audit runs without C.UTF-8, so its grep -P refuses every rule and prints a false clean (bit);
# or a file named by its absolute path, the form a session passes, is looked for under the cwd and reported missing (bit)
check "a covered file runs under C.UTF-8" "\$ LC_ALL=C.UTF-8 bash $(tp "$P/.claude/checks/comment_audit.sh") $TT/proj/untracked.rs|project audit: $TT/proj/untracked.rs locale=C.UTF-8" "$(sed -n '10,11p' <<<"$out" | paste -sd'|')"
# guards: a .py judged by an .rs-only project audit (bit)
check "an uncovered file is named, not audited" \
    "audit: $TT/proj/.claude/checks/comment_audit.sh covers: rs|not covered: changed.py ($TT/proj/.claude/checks/comment_audit.sh reads .rs only)" \
    "$(sed -n '9p;12p' <<<"$out" | paste -sd'|')"

# A triple-quoted string opened after code is data (Lua in a Python test); a docstring is not.
printf 'LUA = r"""\nn = #t.count(a, b)\n-- a note\n"""\nrun(x, """\nk = #t.get("k")\n""")\n\ndef f():\n    """Three\n    docstring\n    lines."""\n    # x = compute(y)\n    return 1\n' > lua_in.py
out="$(LC_ALL=C.UTF-8 bash "$A" lua_in.py)"
# guards: Lua inside a Python string flagged as commented-out code, or the string skip swallowing real comments and docstrings (bit)
check "audit: Lua in a Python string is skipped, real comments and docstrings are flagged" "0|0|1|1" \
    "$(has '#t\.' "$out")|$(has 'a note' "$out")|$(has '^    13:    # x = compute\(y\)$' "$out")|$(has '^    10: 3 lines$' "$out")"
printf '//! Module\n//! header.\nfn a() {}\n// reads UTF-8 text\n// fixes ABC-12\n/// Two\n/// lines.\nfn b() {}\n\tlet c = 1;\t// fixes ABC-13\n' > ref.rs
out="$(LC_ALL=C.UTF-8 bash "$A" ref.rs)"
# guards: UTF-8 read as a ticket reference (bit),
# or a leading //! module header flagged as a long docstring, or a comment on a line that holds a tab
# cut off at the tab, so no kind reads its text (bit)
check "audit: UTF-8 is no reference, a ticket is; a //! header is exempt, a /// run is not" "0|1|0|1|1" \
    "$(has '^    4:' "$out")|$(has '^    5:// fixes ABC-12$' "$out")|$(has '^    1: 2 lines$' "$out")|$(has '^    6: 2 lines$' "$out")|$(has $'^    9:\tlet c = 1;\t// fixes ABC-13$' "$out")"

# The history kinds: lines 9 to 15 each tell one; every other line is a lookalike.
printf '%s\n' '#!/usr/bin/env bash' \
    '# Prints the stamp of a run.' \
    '#' \
    '#     bash story.sh 2026-11-03 (fixed in #412)' \
    '#' \
    '# shellcheck disable=SC2034' \
    '# The stamp is <YYYY-MM-DD>; needs bash 4, git 2.40 and port 8080, like `seen 2026-11-03 at noon`.' \
    '# Under the 30 s timeout; a fetch older than 10 minutes runs again.' \
    '# Reproduced 2026-11-03 on the laptop.' \
    '# The parse took 9 s on the old laptop.' \
    '# Seen three times before the cache was keyed.' \
    '# The quoting is odd because of #412.' \
    '# We decided to keep the old key.' \
    '# The other machine reads it from main.' \
    'x=1  # gives up after about 5 minutes' \
    '# TEMPORARY (2026-11-03, #12): the old key is still read' \
    '# until the reader is rebuilt, as agreed.' \
    'y="a # took 9 s on the old laptop, in a string"' \
    'cat <<\FIX-1' \
    '# Reproduced 2026-11-03 in a heredoc.' \
    'FIX-1' \
    'z="two' \
    '# Reproduced 2026-11-03 in a string that spans lines.' \
    '"' > story.sh
out="$(LC_ALL=C.UTF-8 bash "$A" story.sh)"
# guards: a history kind missed, or one landing on a usage line, a directive, a TEMPORARY marker
# and the line it wraps onto, a placeholder, a version, a limit, a code span, a string or a heredoc
# body (contract: check/run.sh's run_audit reads each `[<kind>]` line and the `<line>:` rows under it)
check "audit: each history kind hits its line, and no lookalike line does" \
    "incident date 9|measurement from one run 10|measurement from one run 15|incident 11|issue or commit number as the reason 12|who said or decided 13|assumes how many machines or people 14|" \
    "$(awk -F: '/^  \[/ { k = substr($1, 4) } /^    [0-9]/ && k ~ /^(incident|measurement|issue or commit|who said|assumes)/ { printf "%s %d|", k, $1 }' <<<"$out")"

# The staged run reads only what the commit adds; the pre-commit, where this tree has one, refuses on it.
G="$TMP/staged"; repo "$G"; cd "$G" || exit 1
mkdir -p skills/x
printf '%s\n' '#!/usr/bin/env bash' '# Reproduced 2026-11-03 on the laptop.' 'f() {' \
    '# Seen three times before the cache was keyed.' ':' '}' > old.sh
printf 'Stamped `<YYYY-MM-DD>`.\n' > skills/x/SKILL.md
git add -A && git commit -q -m base
# Line 5 is the old line 4 under a new indent. Lines 9 to 16 tell no story in four pairs: the odd
# line has the shape of one, the even line is its form in backticks or reworded. Line 18 tells one,
# and so does the reason line 19; line 20 is that reason with the plain tag, and line 21 says
# "bit:" outside any tag. The prose added to SKILL.md has the same two and a reason's clause.
printf '%s\n' '#!/usr/bin/env bash' '# Reproduced 2026-11-03 on the laptop.' 'f() {' \
    '    if true; then' \
    '        # Seen three times before the cache was keyed.' \
    '        :' \
    '    fi' \
    '}' \
    '# e.g. 2026-01-31 in ISO form' \
    '# e.g. ``2026-01-31`` in ISO form' \
    '# gives up after about 5 minutes' \
    '# gives up after a fixed wait' \
    '# see #1 in the list above' \
    '# see `#1` in the list above' \
    '# we tried every candidate; fall back to the default' \
    '# every candidate failed: fall back to the default' \
    '# we used to drop the last row; the check keeps it' \
    '# The parse took 9 s on the old laptop.' \
    '# guards: x (bit: the 2026 audit found it)' \
    '# guards: x (bit)' \
    '# wait a bit: the server is slow to start' > old.sh
printf '%s\n' 'A stamp reads 2026-11-04.' 'A reason line may read (bit).' 'Reproduced 2026-11-03 on the laptop.' \
    'Each check tagged bit: one entry in the ledger.' 'A reason line never reads (bit: a story).' >> skills/x/SKILL.md
mkdir -p vendor; printf '// lib 1.2, built 2026-11-03 (#412)\n' > vendor/lib.js
git add -A
git rev-parse HEAD > .git/CHERRY_PICK_HEAD
picked="$(bash "$A" --staged 2>&1)"; prc=$?
rm .git/CHERRY_PICK_HEAD
# What a finished rebase can leave behind; no rebase is under way.
git rev-parse HEAD > .git/REBASE_HEAD
pre=(bash "$ROOT_DIR/githooks/pre-commit"); [[ -f "${pre[1]}" ]] || pre=(bash "$A" --staged)
out="$("${pre[@]}" 2>&1)"; rc=$?
# guards: a cherry-pick being concluded, an unchanged or a moved line, a literal in backticks, a
# reworded line, a vendored file, a plain date in skill prose, the plain `bit` tag of a reason
# line or the word before a colon outside a tag refuses the commit; or an added line with a history
# kind passes, in a script or a SKILL.md, a reason that tells its incident among them in a comment
# and in skill prose, or a leftover REBASE_HEAD
# switches the check off, or the pre-commit drops the staged run's refusal (safety: an unattended
# session takes a refused commit for a failure, and the two routes out must hold; contract:
# githooks/pre-commit refuses on the `comment-style: refused:` line)
check "staged: a cherry-pick is not read, a leftover REBASE_HEAD is; old, moved, backticked, reworded and vendored lines pass; each bare shape and each story is refused, named once with what to write" \
    "0||1|6|6|1|2|1|1|0|1" \
    "$prc|$picked|$rc|$(has '^ *old\.sh:' "$out")|$(has '^ *old\.sh:(9|11|13|15|18|19): \[' "$out")|$(has '^ *old\.sh:18: \[measurement from one run: keep the limit the code enforces, the commit message holds the reading\] # The parse' "$out")|$(has '^ *skills/x/SKILL\.md:' "$out")|$(has '^ *skills/x/SKILL\.md:4: \[incident date: ' "$out")|$(has '^ *skills/x/SKILL\.md:6: \[incident in a reason line: ' "$out")|$(has 'vendor/' "$out")|$(has 'comment-style: refused: 8 added comment lines tell history' "$out")"

summary
