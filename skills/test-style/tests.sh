#!/usr/bin/env bash
# Tests for test-style/audit.sh: each rule trips once on bad.sh, and clean.sh's lookalikes trip none. Run through skills/test.sh.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"

cd "$TMP" || exit 1
cat > bad.sh <<'EOF'
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
check "no reason given" 1 1
# guards: x (safety)
check "pins a sentence" 1 "$(grep -c 'x' "$ROOT_DIR/skills/a/SKILL.md")"
out="$(run_skill a b X=1)"
check "one line" 1 1
out="$(run_skill a b X=1)"
git init -q "$TMP/r"
# guards:
check "empty reason" 1 1

# feeds it with cat <<IN, as the skill does
check "after a comment that names a heredoc" 1 1
n=$((1 << shift))
check "after a shift, unread" 1 1
EOF
cat > clean.sh <<'EOF'
repo() { git init -q "$1"; }
# guards: the outline drifts from the script (bit)
SK="$ROOT_DIR/skills/a/SKILL.md"
# guards: y (safety)
out="$(cd "$TMP/a" && run_skill a b)"
check "a" 1 1
out="$(cd "$TMP/b" && run_skill a b)"
push_state
out="$(cd "$TMP/b" && run_skill a b)"
sed 's/$/\r/' "$ROOT_DIR/skills/load/SKILL.md" > "$TMP/f/SKILL.md"
git init -q --bare "$TMP/o.git"
x="$(cat <<<"$y")"
# guards: z (safety)
check "after a here-string" 1 1
cat <<E2
check "inside a heredoc whose name has a digit" 1 1
E2
EOF
printf 'def test_x():\n    assert True\n' > x_test.py
# Two repos, each with a ledger where the audit looks for it: private/ in one, the config dir for
# the other, each missing a different entry. u.sh has no section in the ledger of its repo.
mkdir -p led/.git led/private nl/.git cfg
printf '%s\n' '# guards: x (bit)' 'check "has an entry" 1 1' '# guards: y, a reason that wraps' '# onto a second line (bit | safety)' 'check "has: none \"yet\"" 1 1' \
    '# guards: z (bit)' 'x=1' '# guards: w (safety)' 'check "under a later reason" 1 1' > led/t.sh
cp led/t.sh nl/t.sh; cp led/t.sh led/u.sh
printf '%s\n' '# Test notes' '' '## other.sh' '' '### has: none \"yet\"' '- under another file' '' '## t.sh' '' '### has an entry' '- it happened' > led/private/test-notes.md
printf '%s\n' '## t.sh' '' '### has: none \"yet\"' '- it happened' > cfg/test-notes.md
out="$(CLAUDE_CONFIG_DIR="$TMP/cfg" bash "$ROOT_DIR/skills/test-style/audit.sh" bad.sh clean.sh x_test.py nosuch.sh led/t.sh nl/t.sh led/u.sh)"; rc=$?

# guards: a check with no reason to name slips in, the one thing the keep bar asks of each check (contract: check/run.sh's run_test_audit counts each `audit:` line)
check_has "audit: an unguarded check" 1 '^audit: bad\.sh:2 check with no `# guards:` line above it or its block$'
# guards: a test pinning SKILL.md wording slips in unflagged (contract: check/run.sh's run_test_audit)
check_has "audit: a read of the repo's SKILL.md" 1 "^audit: bad\.sh:4 reads a \.md file's wording"
# guards: a second identical run, one subprocess per assertion, slipping in unflagged (contract: check/run.sh's run_test_audit; the suite's time limit)
check_has "audit: the same run twice with only checks between" 1 '^audit: bad\.sh:7 same run as line 5 '
# guards: a per-case git init beside a template, slow fixture setup, slipping in unflagged (contract: check/run.sh's run_test_audit; the suite's time limit)
check_has "audit: git init per case where test-lib.sh gives a template" 1 '^audit: bad\.sh:8 git init per case'
# guards: a check tagged bit passing with no incident on record, an entry counted from another
# file's section or looked for in the other ledger place, a tag claimed by the check of a later
# reason, or a file with no section in the ledger given a hit per tagged check (contract:
# setup/apply.sh makes private/test-notes.md with no section, test-style/SKILL.md names both places,
# the heading the hit prints and the note, and check/run.sh's run_test_audit counts each `audit:` line)
check "audit: a bit check with no ledger entry, in a repo with private/ and in one without; a file with no section gets a note and no hit" "1|1|2|1" \
    "$(has '^audit: led/t\.sh:5 tagged bit with no entry in the test ledger: write the incident under `### has: none \\"yet\\"` in the `## t\.sh` section of .*/led/private/test-notes[.]md$' "$out")|$(has '^audit: nl/t\.sh:2 tagged bit with no entry in the test ledger: write the incident under `### has an entry` in the `## t\.sh` section of .*/cfg/test-notes[.]md$' "$out")|$(has '^audit: (led|nl)/' "$out")|$(has '^note: led/u\.sh has 2 checks tagged bit and no section in .*/led/private/test-notes[.]md$' "$out")"
# guards: false hits on a builder's own init, a bare origin, another cd, a run after a fixture change, a fixture copied from SKILL.md, a .md read under a `bit` reason, a bit check in a file of no repo (bit),
# a here-string or a digit in a heredoc name; a test file in another language reported clean having been read as shell, an
# empty guards reason passed, one unreadable file ending the audit of the rest, or a `<<` in a comment or in arithmetic
# read as a heredoc with no end, so the rest of the file is reported clean unread (contract: /check's test-audit line)
check "audit: clean.sh's lookalikes pass, a Python test is not covered, an empty reason is a hit, an unreadable file is named, the count and exit status hold" \
    "0|1|1|1|2|test-style: 9 hits|1" "$(has '^audit: clean\.sh' "$out")|$(has '^not covered: x_test\.py ' "$out")|$(has '^audit: bad\.sh:9 `# guards:` with no reason' "$out")|$(has '^cannot read: nosuch\.sh$' "$out")|$(has '^audit: bad\.sh:(13 check with no `# guards:` line|14 `<<` opens a heredoc `shift` that never closes)' "$out")|$(tail -n1 <<<"$out")|$rc"
mkdir -p "$TMP/cp/skills/test-style"; cp "$ROOT_DIR"/skills/test-style/{run,audit}.sh "$TMP/cp/skills/test-style/"; cp "$ROOT_DIR/skills/env-lib.sh" "$TMP/cp/skills/"
# A bare run in a project with an addendum of its own and one changed test file.
R="$TMP/rp"; repo "$R"; mkdir -p "$R/.claude/local"; printf 'Local forms.\r\n' > "$R/.claude/local/test-style.md"; cp bad.sh "$R/tests.sh"
out="$(cd "$R" && bash "$TMP/cp/skills/test-style/run.sh" 2>&1)"
# guards: run.sh prints the audit's path as /tmp/..., which the file tools cannot open (bit | platform: Git Bash /tmp paths)
check "run: the command line names the audit at its tool path" "\$ bash $(tp "$TMP/cp/skills/test-style/audit.sh") tests.sh" "$(grep '^\$ ' <<<"$out")"
# guards: the project's addendum printed after the files are looked up, so a bare run with no test file changed prints none of it
# (contract: CLAUDE.md, a skill reads its addendum before its first step; platform: CRLF)
check "run: the project's addendum comes first on a bare run, without CRs" "--- local/test-style.md (wins over this file) ---|Local forms.|--- end of local/test-style.md ---" "$(head -n 3 <<<"$out" | paste -sd'|')"

summary
