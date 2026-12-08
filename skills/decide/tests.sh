#!/usr/bin/env bash
# Tests for the decide scripts: context.sh, append.sh. Run through skills/test.sh.
# shellcheck disable=SC2154  # out and rc are set by test-lib.sh's capture
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
MID=$'\302\267' EM=$'\342\200\224'     # a middle dot and an em dash, which the readers must accept
today="$(date +%F)"
crs() { tr -cd '\r' < "$1" | wc -c | tr -d ' '; }
dec() {  # dec <title> <why> [env...]: append one entry, its output in $out and status in $rc
    local t="$1" w="$2"; shift 2
    TITLE="$t" CHOSE=c WHY="$w" REJECTED=r AFFECTS=a SUPERSEDES='' SLUG=new-slug capture decide append "$@"
}

P="$TMP/proj"; proj "$P" 'PEOPLE="solo"'
cd "$P" || exit 1
F="$P/.claude/work/decisions.md"

# --- context
capture decide context
# guards: a handoff named when there is none, or the path printed as /tmp/... (bit | contract:
# decide/SKILL.md step 1 reads the first line | platform: a /tmp path the file tools cannot open)
check "context: no file yet, no handoff" "docs=$TT/proj/.claude handoff=none tracker=none|no $TT/proj/.claude/work/decisions.md yet: append.sh creates it" "$(paste -sd'|' <<<"$out")"

# --- append on a new file
dec 'Pick a thing' because
# guards: the heading shape changing, so context.sh's `^## <date>` match stops seeing entries
# (contract: decide/context.sh's entry reader, decide/SKILL.md step 3 relays the appended line)
check "append: a new untracked file, the template, a blank line, the untimed entry" "appended to $TT/proj/.claude/work/decisions.md; the file is not tracked by git yet, so there is no diff to check|1||## $today - Pick a thing|**Chose:** c|**Why:** because|**Rejected:** r|**Affects:** a" "$out|$(has '^## <YYYY-MM-DD> - <short title>$' "$(cat "$F")")|$(sed -n '/^\*\*Supersedes:\*\* <earlier/{n;p}' "$F")|$(sed -n '/^## '"$today"' - Pick a thing/,$p' "$F" | paste -sd'|')"
git -C "$P/.claude" add -A && git -C "$P/.claude" commit -q -m decisions
dec 'With supersedes' because SUPERSEDES='2026-10-01 - Pick a thing'
# guards: append rewriting a past line, or an LF file gaining CRs (safety: decisions.md is append-only
# | contract: decide/SKILL.md step 3 reads `<n> 0`)
check "append: numstat with 0 deletions, no restore line, Supersedes when set, LF kept" "1|0|1|0" "$(has $'^[0-9]+\t0\twork/decisions.md$' "$out")|$(has 'Restore' "$out")|$(has '^\*\*Supersedes:\*\* 2026-10-01 - Pick a thing$' "$(cat "$F")")|$(crs "$F")"

# --- context with KEYWORDS: whole entries, case-insensitive, the template never matches
KEYWORDS='zebra|\*\*SUPERSEDES:' capture decide context
# guards: awk -v mangling a backslash regex, an entry cut short, a body line or the case ignored, or
# the template counted (contract: decide/SKILL.md step 1 reads `matches: <n> of <m>`)
check "context: KEYWORDS header, the entry matched in its body printed whole, the count" "--- entries of ${F/#"$TMP"/$TT} matching 'zebra|\*\*SUPERSEDES:'|N:## $today - With supersedes|**Chose:** c|**Why:** because|**Rejected:** r|**Affects:** a|**Supersedes:** 2026-10-01 - Pick a thing|matches: 1 of 2 entries" "$(sed -E '1d; s/^[0-9]+:/N:/' <<<"$out" | grep -v '^$' | paste -sd'|')"

# --- a deletion stops the append and names the line, even where numstat would pair it with the new
# entry's identical line and report 0; a missing final newline does not
C="$TMP/coderepo"; repo "$C"; mkdir -p "$C/.claude/work"; echo 'PEOPLE="solo"' > "$C/.claude/project.conf"
git -C "$P/.claude" show :work/decisions.md > "$C/.claude/work/decisions.md"
git -C "$C" add -A && git -C "$C" commit -q -m 'docs in the code repo'
sed -i '/^\*\*Why:\*\* because$/d' "$C/.claude/work/decisions.md"
cd "$C" || exit 1
dec 'After a deletion' because
in_code="$(has '^deletions in work/decisions\.md: ' "$out")|$rc"
cd "$P" || exit 1
sed -i '/^\*\*Why:\*\* because$/d' "$F"
gone="$(git -C "$P/.claude" show :work/decisions.md | grep -n '^\*\*Why:\*\* because$' | head -n1 | cut -d: -f1)"
before="$(cat "$F")"
dec 'After a deletion' because
# guards: a changed past decision going unreported (safety: decisions.md is append-only)
# guards: the session told to restore the file, which drops every entry appended since the last save (bit | safety)
# guards: the staged file read as empty where the code repo tracks .claude/, so the deletion passes
# (safety; a run of its own: only a .claude/ below its repo's root shows it)
check "append: a deletion names the staged line, appends nothing, exit 1, prints no restore command" "deletions in work/decisions.md: a past entry changed, so nothing was appended; these lines of the staged file changed or went:|  $gone: **Why:** because|Report these lines to the user and stop: never restore, rewrite or commit the file yourself.|1|same|0|1|1" "$(head -n3 <<<"$out" | paste -sd'|')|$rc|$([[ "$(cat "$F")" == "$before" ]] && echo same)|$(has 'checkout' "$out")|$in_code"
git -C "$P/.claude" checkout -q -- work/decisions.md
printf '%s' "$(cat "$F")" > "$F"; git -C "$P/.claude" commit -qam 'no final newline'
dec 'After no newline' because
# guards: the session told to run `checkout --`, which drops every uncommitted change (safety)
check "append: a missing final newline is explained, not restored" "the one deletion is the last line gaining its final newline; no past entry changed" "$(tail -n1 <<<"$out")"
# Untracked from here: the cases below rewrite the file, which a tracked file refuses as a changed past entry.
git -C "$P/.claude" rm -q --cached work/decisions.md

# --- a timed file whose newest entry carries the old separators
printf '# Decisions\n\n## <YYYY-MM-DD> <HH:MM> - <author> - <title>\n**Chose:**\n\n## 2026-10-19 10:00 - Alice - Old C:\\new one\n**Chose:** x\n\n*old-slug %s decided 2026-10-19 10:00 %s Alice.*\n' "$MID" "$EM" > "$F"
dec 'Next thing' because
new="$(sed -n '/Next thing/,$p' "$F")"
# guards: the old separators copied into a new entry, which the refusal then blocks, or a newest
# heading that holds a backslash never matched, so the entry gets no stamp (bit)
check "append: timed heading, the stamp followed with ' - ' and today's date, ASCII" "1|1|0" "$(has "^## $today [0-9]{2}:[0-9]{2} - Test - Next thing\$" "$new")|$(has "^\*new-slug - decided $today [0-9]{2}:[0-9]{2} - Test\.\*\$" "$new")|$(ascii "$new")"

# --- CRLF is kept
printf '# Decisions\r\n\r\n## <YYYY-MM-DD> - <short title>\r\n**Chose:**\r\n' > "$F"
dec 'Crlf one' because
# guards: eol detection writing LF lines into a CRLF file (platform: CRLF, a project's decisions.md is CRLF)
check "append: CRLF kept on every line" "$(wc -l < "$F" | tr -d ' ')" "$(crs "$F")"
REFUSED="non-ASCII separator in the entry (an em dash, a middle dot, or any non-ASCII run with a space on each side, such as an arrow): rewrite that sentence (comma, colon, parentheses or two sentences)"
before="$(cat "$F")"
dec "Dashed${EM}title" because; o1="$out"
dec Dotted "a $MID b"; r2=$rc
mv "$F" "$F.aside"; dec Dotted "a $MID b"; made="$([[ -e "$F" ]] && echo made || echo none)"; mv "$F.aside" "$F"
# guards: the refusal limited to timed entries, spaced dashes or body lines again, or the middle dot
# dropped from it (bit | contract: decide/SKILL.md step 3 rewrites on this line); a caller
# checking the exit status takes a refusal for a write, or a refused entry still creates the file
check "append: refuses an unspaced em dash in an untimed title and a middle dot, exit 1, writing and creating nothing" "$REFUSED|$REFUSED|1|$before|none" "$o1|$out|$r2|$(cat "$F")|$made"

# --- the same project re-shaped as shared: always timed and stamped
rm "$F"
printf 'PEOPLE="shared"\n' > "$P/.claude/project.conf"
printf 'test@example.com tester Test Person\n' > "$P/.claude/work/owners.txt"
env_forget
dec 'Shared one' because
# guards: a shared entry without author and time, which union merge cannot order (safety | platform:
# a union merge keeps both sides' lines in no set order)
check "append shared: heading and stamp" "## $today HH:MM - Test - Shared one|**Chose:** c|**Why:** because|**Rejected:** r|**Affects:** a||*Decision logged $today HH:MM - Test.*" "$(sed -n '/Shared one/,$p' "$F" | sed -E 's/[0-9]{2}:[0-9]{2}/HH:MM/' | paste -sd'|')"
rm "$F" "$P/.claude/work/owners.txt"

# --- the first line under tracker=gh, with a repo and without
printf '%s\n' 'PEOPLE="solo"' 'TRACKER_CLI=gh' 'TRACKER_REPO=acme/x' > "$P/.claude/project.conf"
env_forget
capture decide context
# guards: the repo missing from the first line (contract: decide/SKILL.md steps 1 and 4 read repo=)
check "context: gh names the repo, and no repo=NONE line" "docs=$TT/proj/.claude handoff=none tracker=gh repo=acme/x|0" "$(head -n1 <<<"$out")|$(has '^repo=NONE' "$out")"
printf '%s\n' 'PEOPLE="solo"' 'TRACKER_CLI=gh' > "$P/.claude/project.conf"
env_forget
capture decide context
# guards: context.sh dropping env_guard_note, so a session calls gh with no repo (bit |
# contract: decide/SKILL.md step 1)
check "context: repo=NONE is followed by the no-gh line" "docs=$TT/proj/.claude handoff=none tracker=gh repo=NONE|repo=NONE: no gh call, with -R or without; TRACKER_REPO is empty in project.conf, so ask which repo the issues live on" "$(head -n2 <<<"$out" | paste -sd'|')"

# --- a routing addendum: ROUTE lines after the addendum, wrapped items joined
mkdir -p "$P/.claude/local"
printf '%s\n' '# addendum' '' '1. **Where a decision goes.** Three cases:' \
    '   - **It changes `style.md`**: not decidable here. Open a' '     `review.md` item.' \
    "   - **It renames a public command**: a \`review.md\` item, not a \`decisions.md\` entry." \
    '   - **Otherwise**: a `decisions.md` entry.' '' '2. **A `decisions.md` entry**, appended at the bottom.' > "$P/.claude/local/decide.md"
capture decide context
ROUTE_APPLY="ROUTE: apply each rule above, before any question or append.sh, to every thread that touches another owner's practice, a shared file or anything the rule names; never judge a rule away; when unsure, route it and say \"routed by local/decide.md: <rule>\". A routed thread is written where the rule says and gets no decisions.md entry"
# guards: a routed decision written to decisions.md, a wrapped rule cut short, or the block out of
# order (bit | contract: decide/SKILL.md step 1)
check "context: the addendum, the routing header, one ROUTE line per rule, the reminder, then the entries" "--- local/decide.md (wins over this file) ---|== routing (from local/decide.md)|ROUTE: It changes \`style.md\`: not decidable here. Open a \`review.md\` item.|ROUTE: It renames a public command: a \`review.md\` item, not a \`decisions.md\` entry.|$ROUTE_APPLY|no $TT/proj/.claude/work/decisions.md yet: append.sh creates it" "$(grep -E '^(--- local|== routing|ROUTE: |no )' <<<"$out" | paste -sd'|')"
echo 'Use the bold labels.' > "$P/.claude/local/decide.md"
capture decide context
# guards: an addendum without a rule printed as no routing block, or with a ROUTE line (contract:
# decide/SKILL.md step 1 reads `routing: none`)
check "context: an addendum without a routing rule comes first, then routing: none and no ROUTE line" "--- local/decide.md (wins over this file) ---|Use the bold labels.|== routing (from local/decide.md)|routing: none matched the routing phrases; a rule worded otherwise in the addendum above still applies|0" "$(sed -n '/^--- local/,/^routing: none/p' <<<"$out" | paste -sd'|')|$(has '^ROUTE:' "$out")"

# --- a family root (a .claude with no work/): context.sh stops, append.sh writes nothing
FAM="$TMP/fam"; mkdir -p "$FAM/.claude" "$FAM/sub"; echo 'PEOPLE="solo"' > "$FAM/.claude/project.conf"
cd "$FAM/sub" || exit 1
KEYWORDS=port capture decide context
# guards: context.sh not calling env_guard (bit)
check "context: a family root prints the STOP and its instruction, exit 1" "STOP: $(tp "$FAM/.claude") has no work/: a family root, not a project. cd into a project (one with its own .claude/work/), or set up a new project with its own .claude/work/|Report this line and ask; never cd on your own.|1" "$(paste -sd'|' <<<"$out")|$rc"
dec 'Keep the port' because
# guards: append creating a work/ or printing `appended` at a family root, where a direct call from
# /done or /spec has no context.sh stop before it (bit | contract: decide/SKILL.md step 3 ends the turn)
check "append: a family root gets the guard's STOP, exit 1, never 'appended', no work/" "STOP: $(tp "$FAM/.claude") has no work/: a family root, not a project. cd into a project (one with its own .claude/work/), or set up a new project with its own .claude/work/|1|0|no" "$(head -n1 <<<"$out")|$rc|$(has appended "$out")|$([[ -e "$FAM/.claude/work" ]] && echo yes || echo no)"

# --- outside a git repo the entry is still appended
N="$TMP/nogit"; mkdir -p "$N/.claude/work"; echo 'PEOPLE="solo"' > "$N/.claude/project.conf"
cd "$N" || exit 1
dec 'No git' because
# guards: append exiting non-zero outside a git repo (bit)
check "append: outside a git repo it appends, says so and exits 0" "appended to $TT/nogit/.claude/work/decisions.md; $TT/nogit/.claude is not a git repo, so there is no diff to check|1|0" "$out|$(has "^## $today - No git\$" "$(cat "$N/.claude/work/decisions.md")")|$rc"
yes '**Why:** a line of prose about as long as a decisions.md line.' | head -c 65536 > "$N/.claude/work/decisions.md"
rc=0; TITLE=Big CHOSE=c WHY=w REJECTED=r AFFECTS=a SLUG=s timeout 20 bash "$ROOT_DIR/skills/decide/append.sh" >/dev/null || rc=$?
# guards: a here-string of 64 KiB never returning under Git Bash, so every /decide hung (bit |
# platform: a Git Bash here-string)
check "append: a 64 KiB decisions.md appends, no hang" "0|1" "$rc|$(grep -c '^## [0-9-]* - Big$' "$N/.claude/work/decisions.md")"

summary
