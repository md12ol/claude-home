#!/usr/bin/env bash
# Tests for the trap scripts: shape.sh, append.sh, retire.sh, promote.sh. Run through skills/test.sh.
# shellcheck disable=SC2154  # out and rc are set by test-lib.sh's capture
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
MID=$'\302\267' EM=$'\342\200\224'     # a middle dot and an em dash, which the readers must accept
today="$(date +%F)"
os="$(os_name)"
crs() { tr -cd '\r' < "$1" | wc -c | tr -d ' '; }

# A config repo fixture: env.sh resolves GLOBAL_TRAPS from CLAUDE_CONFIG_DIR when it holds these files.
# Its hooks are the ones under test, so the scripts load this lib.sh rather than the live one. Its
# .gitignore hides traps.local.md, as a clone's allow-list does: the shape cases leave one here,
# where the config dir is the clone, and git status then shows only what append writes.
CFG="$TMP/cfg"; repo "$CFG"; : > "$CFG/install.sh"; : > "$CFG/project.conf.example"
printf '# Traps\n\nMachine-wide.\n\n### <the mistake it prevents>\n- Applies: all\n- Bites when:\n- Instead:\n- Why:\n- Added: <YYYY-MM-DD> - <slug, or "from <project>">\n' > "$CFG/traps.md"
mkdir "$CFG/hooks"; cp "$S/env.sh" "$S/lib.sh" "$CFG/hooks/"; printf 'traps.local.md\n' > "$CFG/.gitignore"
git -C "$CFG" add -A && git -C "$CFG" commit -q -m fixture
# A config dir with the hooks under test and no config repo files, so there is no global traps file.
mkdir -p "$TMP/nocfg/hooks"; cp "$S/env.sh" "$S/lib.sh" "$TMP/nocfg/hooks/"
G="$CFG/traps.md"
GV="$CFG/private/traps.md"; GVP="$(tp "$GV")"   # as the scripts print it

# --- shape
P="$TMP/proj"; proj "$P" 'PEOPLE="solo"'; PP="$(tp "$P")"
cd "$P" || exit 1
T="$P/.claude/work/traps.md"
bold='# Traps\n\n### <the mistake it prevents>\n- **Bites when:**\n- **Do this instead:**\n- **Why:**\n- **Added:** <YYYY-MM-DD> - <slug>\n\n### Old trap\n- **Bites when:** x\n- **Do this instead:** y\n- **Why:** z\n- **Added:** 2026-10-01 - old-trap\n'
rm -f "$T"; mkdir -p "$P/.claude/local"; printf 'Reproduce in the sandbox.\n' > "$P/.claude/local/trap.md"
ADDENDUM=1 capture trap shape CLAUDE_CONFIG_DIR="$TMP/nocfg"
add="$(paste -sd'|' <<<"$out")|$([[ -e "$T" ]] && echo made || echo none)"; rm -r "$P/.claude/local"
printf "$bold" > "$T"
capture trap shape CLAUDE_CONFIG_DIR="$TMP/nocfg"
zero="$(CLAUDE_CONFIG_DIR="$CFG" bash "$ROOT_DIR/skills/traps.sh" 2>&1 | paste -sd'|')"
# guards: the no-global line promote's early stop keys on, labels.sh misreading bold labels, or the
# path printing as /tmp/... (contract: trap/SKILL.md steps 2 and 5 | platform: a /tmp path the file tools cannot open);
# or step 0's addendum read creates traps.md before the reproducer is answered (contract: trap/SKILL.md step 1 writes nothing);
# or a public file holding the template alone reported as no global file (contract: load/SKILL.md reports the `global:` counts;
# its own run, since no other case reads a global file without entries)
check "shape: ADDENDUM=1 prints the addendum alone and writes nothing; no global file says so; bold labels and the project titles with line numbers; traps.sh counts a file of no entries" "--- local/trap.md (wins over this file) ---|Reproduce in the sandbox.|none#no global traps file here: writing the project file|scope=project file=$TT/proj/.claude/work/traps.md labels: - **Bites when:** | - **Do this instead:** | - **Why:** | - **Added:** - slug=yes|== titles in $TT/proj/.claude/work/traps.md (1)|9:### Old trap#global: 0 entries; applying on $os:|applying: 0" "$add#$(paste -sd'|' <<<"$out")#$zero"
printf '\n### Win only\n- Applies: windows\n- Bites when: b\n\n### Mac only\n- Applies: macos\n- Bites when: b\n\n### Everywhere\n- Applies: all\n- Bites when: b\n' >> "$G"
printf '# Private traps\n\n### <t>\n- Applies: all\n\n### Mine\n- Applies: none\n' > "$CFG/traps.local.md"
SCOPE=global capture trap shape CLAUDE_CONFIG_DIR="$CFG"
# guards: SCOPE=global resolves to the project file or the public one, or loses a title of either
# global file (contract: trap/SKILL.md steps 2 and 4 take titles from these lists)
check "shape: global scope names the private file and lists every title of both global files" "scope=global file=$TT/cfg/traps.local.md labels: - Bites when: | - Instead: | - Why: | - Added: - slug=yes|== titles in $TT/cfg/traps.md (3)|12:### Win only|16:### Mac only|20:### Everywhere|== titles in $TT/cfg/traps.local.md (1)|6:### Mine" "$(sed -n '1p;/^== titles in .*cfg/,$p' <<<"$out" | paste -sd'|')"
capture trap shape CLAUDE_CONFIG_DIR="$CFG"
want="12:### Win only|"; [[ "$os" == macos ]] && want="16:### Mac only|"; [[ "$os" == linux ]] && want=""
n=2; [[ -n "$want" ]] || n=1
# guards: the scope question vanishes (bit), Global recommended with no TRAP_REC
# (bit), TRAP_REC=global not putting Global first and
# recommended, or the OS filter shows another OS's global traps (contract: trap/SKILL.md step 2
# quotes the question, recommends by the mechanism and checks these titles)
rec="$(run_skill_env trap shape CLAUDE_CONFIG_DIR="$CFG" TRAP_REC=global)"
check "shape: project scope asks the scope question, Project recommended by default, Global with TRAP_REC=global, and lists the global titles applying here" "1|1|1|1|1|== titles in $TT/cfg/traps.md applying on $os ($n)|${want}20:### Everywhere|== titles in $TT/cfg/traps.local.md applying on $os (0)" "$(has '^== scope question' "$out")|$(has "^  a\. Project \($TT/proj/\.claude/work/traps\.md\) \(Recommended\)" "$out")|$(has "^  b\. Global \($TT/cfg/traps\.local\.md\)" "$out")|$(has "^  a\. Global \($TT/cfg/traps\.local\.md\) \(Recommended\)" "$rec")|$(has "^  b\. Project \($TT/proj/\.claude/work/traps\.md\):" "$rec")|$(sed -n '/applying on/,$p' <<<"$out" | paste -sd'|')"
git -C "$CFG" checkout -q -- traps.md

# --- append
printf "$bold" | sed 's/$/\r/' > "$T"
lines_before="$(wc -l < "$T" | tr -d ' ')"
TITLE='New trap' BITES='doing a' INSTEAD='do `b --c` instead' WHY='because. Not reproduced: needs a fresh install' SLUG=new-trap capture trap append
body="$(tr -d '\r' < "$T")"
# guards: a label lost (an empty label writes a broken entry), a CRLF file turned mixed, or a past
# line removed (bit | platform: a CRLF file read as text | safety)
check "append: silent, the file's own bold labels after a blank line, CRLF kept, nothing removed" "|### New trap|- **Bites when:** doing a|- **Do this instead:** do \`b --c\` instead|- **Why:** because. Not reproduced: needs a fresh install|- **Added:** $today - new-trap|1|$(wc -l < "$T" | tr -d ' ')|$lines_before" "$out|$(sed -n '/^### New trap/,$p' <<<"$body" | paste -sd'|')|$(has '^$' "$(sed -n '/old-trap/,/^### New trap/p' <<<"$body")")|$(crs "$T")|$(head -n "$lines_before" <<<"$body" | wc -l | tr -d ' ')"
printf '# Traps\n\n### First trap\n- Bites when: x\n- Instead: y\n- Why: z\n- Added: 2026-10-01' > "$T"   # no final newline
TITLE='Second' BITES=b INSTEAD=i WHY='Reproduced 2026-10-01: w' SLUG=second capture trap append
# guards: the entry glued onto a last line with no final newline, or an LF file gaining CRs (safety)
check "append: plain labels, no slug, after a file without a final newline, LF kept" "- Added: 2026-10-01||### Second|- Bites when: b|- Instead: i|- Why: Reproduced 2026-10-01: w|- Added: $today|0" "$(sed -n '/^- Added: 2026-10-01/,$p' "$T" | paste -sd'|')|$(crs "$T")"
before="$(cat "$T")"
TITLE='Third' BITES=b INSTEAD=i WHY=w SLUG=third capture trap append; nomark="$out|$rc"
SCOPE=global TITLE='Bad applies' APPLIES='win' BITES=b INSTEAD=i WHY='Not reproduced: w' SLUG=x capture trap append CLAUDE_CONFIG_DIR="$CFG"
# guards: an entry written with no reproducer mark, which /trap step 1 requires, or a global entry
# whose Applies: list traps.sh cannot match on any OS (contract: skills/traps.sh reads Applies:)
check "append: a WHY with no mark and an unknown APPLIES are refused, exit 1, nothing written" \
    "NOT APPENDED: WHY holds neither \`Reproduced <YYYY-MM-DD>: ...\` nor \`Not reproduced: <why>\`; add the mark and run it again|1|NOT APPENDED: APPLIES 'win' is neither all nor words from windows linux macos|1|$before" "$nomark|$out|$rc|$(cat "$T")"
# The installed layout of a clone without private/: ~/.claude/hooks links into it, and the private
# file is the config dir's traps.local.md, outside the clone.
H="$TMP/home"; mkdir -p "$H/.claude"; link "$CFG/hooks" "$H/.claude/hooks"
SCOPE=global TITLE='Local one' APPLIES=all BITES=b INSTEAD=i WHY='Not reproduced: w' SLUG=local-one capture trap append HOME="$H" CLAUDE_CONFIG_DIR=
loc="$out|$(sed -n '1p;/^### Local one/,$p' "$H/.claude/traps.local.md" | paste -sd'|')|$(git -C "$CFG" status --porcelain)"
mkdir "$CFG/private"; env_forget
SCOPE=global TITLE='Global one C:\tmp' APPLIES='windows' BITES=b INSTEAD=i WHY='Not reproduced: w' SLUG=global-one capture trap append CLAUDE_CONFIG_DIR="$CFG"
# One more run, for the clone without private/.
# guards: a user's global entry dirtying a clone without private/, which then stops updating
# (safety); the line telling the session what to commit, or the entry written to the public file or in the wrong format
# (contract: trap/SKILL.md step 3 relays the global line)
check "append global: traps.local.md outside a clone without private/, clone clean; private/traps.md with it, made with its header, and no commit asked where git tracks nothing of the folder" \
    "global: $TT/home/.claude/traps.local.md, not tracked; nothing to commit|# Private traps|### Local one|- Applies: all|- Bites when: b|- Instead: i|- Why: Not reproduced: w|- Added: $today - local-one| / global: $GVP, not tracked; nothing to commit|# Private traps|### Global one C:\\tmp|- Applies: windows|- Bites when: b|- Instead: i|- Why: Not reproduced: w|- Added: $today - global-one|?? private/|0|0" \
    "$loc / $out|$(sed -n '1p;/^### Global one/,$p' "$GV" | paste -sd'|')|$(git -C "$CFG" status --porcelain)|$(has 'Global one' "$(cat "$T")")|$(has 'one' "$(cat "$G")")"

# --- append: the em-dash refusal
TREFUSED="non-ASCII separator outside a code span (an em dash, a middle dot, or any non-ASCII run with a space on each side, such as an arrow): rewrite that sentence (comma, colon, parentheses or two sentences), then run append.sh again once"
before="$(cat "$T")"
TITLE="T${EM}u" BITES=b INSTEAD=i WHY='Not reproduced: w' SLUG=t capture trap append; o1="$out"
TITLE=T BITES="a $MID b" INSTEAD=i WHY='Not reproduced: w' SLUG=t capture trap append
# guards: the refusal back to spaced-only or body-only, or the middle dot dropped from it, so a dash
# reaches traps.md, or the field it is in left unnamed (bit | contract: trap/SKILL.md step 3
# rewrites the named field)
check "append: refuses an unspaced em dash in the title and a middle dot, naming the field, writing nothing" "$TREFUSED|  TITLE: T${EM}u|$TREFUSED|  BITES: a $MID b|$before" "$(paste -sd'|' <<<"$o1")|$(paste -sd'|' <<<"$out")|$(cat "$T")"

# --- retire: with a template and without one
printf "$bold" | sed 's/$/\r/' > "$T"
printf '# Retired\n\n### <title>\n- **Bit when:**\n- **What happened:**\n- **Fixed by:**\n\n*Retired <YYYY-MM-DD> - <author> %s <slug>.*\n' "$MID" > "$P/.claude/work/traps_retired.md"
git -C "$P/.claude" add -A && git -C "$P/.claude" commit -q -m 'traps to retire'
TITLE='Old trap' BIT_WHEN=b WHAT=w FIXED_BY='abc1234 (2026-10-20)' SLUG=old-trap capture trap retire
# guards: retire.sh losing the entry, misfilling its template or breaking the CRLF file (bit |
# contract: trap/SKILL.md step 4 reads `retired to`)
check "retire: reports the file and diffstat, fills the template, moves the entry, keeps template and CRLF" "retired to $PP/.claude/work/traps_retired.md|1|### Old trap|- **Bit when:** b|- **What happened:** w|- **Fixed by:** abc1234 (2026-10-20)||*Retired $today - Test - old-trap.*|0|1|$(wc -l < "$T" | tr -d ' ')" "$(head -n1 <<<"$out")|$(has '^ work/traps\.md +\| +[0-9]+ -+$' "$out")|$(sed -n '/^### Old trap/,$p' "$P/.claude/work/traps_retired.md" | paste -sd'|')|$(has '^### Old trap' "$(cat "$T")")|$(has '^### <the mistake it prevents>' "$(tr -d '\r' < "$T")")|$(crs "$T")"
printf "$bold" > "$T"
rm "$P/.claude/work/traps_retired.md"
# With both repos set aside .claude/ is in no git repo, where the closing diffstat fails.
mv "$P/.git" "$P/.git.off" && mv "$P/.claude/.git" "$P/.claude/.git.off"
TITLE='Old trap' BIT_WHEN=b WHAT=w FIXED_BY='PR #7' SLUG=old-trap capture trap retire
mv "$P/.git.off" "$P/.git" && mv "$P/.claude/.git.off" "$P/.claude/.git"
# guards: the entry removed from traps.md but written nowhere, here where no traps_retired.md exists
# yet (safety); or a retire that worked exiting non-zero where .claude/ is no git repo, so the
# session runs it again (contract: trap/SKILL.md step 4 takes a failed call as not retired)
check "retire: with no traps_retired.md one is made, and the entry moves as written plus Fixed by" "retired to $PP/.claude/work/traps_retired.md (created)|### Old trap|- **Bites when:** x|- **Do this instead:** y|- **Why:** z|- **Added:** 2026-10-01 - old-trap|- **Fixed by:** PR #7; retired $today - Test.|0|0" "$(head -n1 <<<"$out")|$(sed -n '/^### Old trap/,$p' "$P/.claude/work/traps_retired.md" | paste -sd'|')|$(has '^### Old trap' "$(cat "$T")")|$rc"
tb="$(cat "$T")"; git -C "$CFG" add -A && git -C "$CFG" commit -q -m "global one"
SCOPE=global TITLE='Global one C:\tmp' capture trap retire CLAUDE_CONFIG_DIR="$CFG"
# guards: SCOPE=global retiring from the project file, missing an entry of the private file, or
# taking a neighbour with it (bit | safety)
# guards: awk -v turning the title's backslash into a tab, so the entry is never found (bit | platform: Windows paths in titles)
check "retire global: removes only that entry from the private file that holds it, the project file untouched" "removed from $GVP (global traps keep no retired file)|1|0|1|1" "$(head -n1 <<<"$out")|$(has 'private/traps\.md +\|' "$out")|$(has '^### Global one' "$(cat "$GV")")|$(has '^### <the mistake it prevents>' "$(cat "$GV")")|$([[ "$(cat "$T")" == "$tb" ]] && echo 1)"
printf '%s\n' '' '### Dup' '- Why: first' '' '### Dup' '- Why: second' >> "$G"
SCOPE=global TITLE='Dup' capture trap retire CLAUDE_CONFIG_DIR="$CFG"
# guards: a retire of one of two same-named entries deletes both, while only the first was copied,
# or an entry of the public file not found (safety)
check "retire: of two same-named entries in the public file only the first goes, no trailing blank line" "1|- Why: second|- Why: second" "$(has '^### Dup' "$(cat "$G")")|$(grep -A1 '^### Dup' "$G" | tail -n1)|$(tail -n1 "$G")"

# --- promote: move (solo)
printf "$bold" > "$T"
git -C "$P/.claude" add -A && git -C "$P/.claude" commit -q -m traps
TITLE='Old trap' APPLIES='windows linux' capture trap promote CLAUDE_CONFIG_DIR="$CFG"
# guards: the move losing or duplicating the entry, or leaving a trailing blank line (bit |
# contract: trap/SKILL.md step 5 reads `promoted:` and the global line);
# or the project's name written into the public file (safety: that file is tracked, so a write there goes wherever the clone is pushed and blocks its updates)
check "promote: names the title, the move, both diffs and the branch; global format in the private file; no trailing blank line" "promoted: Old trap|moved to $GVP|1|1|1|### Old trap|- Applies: windows linux|- Bites when: x|- Instead: y|- Why: z|- Added: $today - from proj|0|0|- **Added:** <YYYY-MM-DD> - <slug>|1" "$(head -n2 <<<"$out" | paste -sd'|')|$(has 'work/traps.md' "$out")|$(has 'private/traps\.md +\|' "$out")|$(has "^global: $GVP on branch main, uncommitted; " "$out")|$(sed -n '/^### Old trap/,$p' "$GV" | paste -sd'|')|$(has 'from proj$' "$(cat "$G")")|$(has '^### Old trap' "$(cat "$T")")|$(tail -n1 "$T")|$(tail -c1 "$T" | grep -c '^$')"
printf '# Traps\r\n\r\n### Only C:\\tmp\r\n- Bites when: x\r\n- Instead: y\r\n- Why: z\r\n- Added: 2026-10-01\r\n' > "$T"
TITLE='Only C:\tmp' capture trap promote CLAUDE_CONFIG_DIR="$CFG"
# guards: awk on Git Bash dropping the CRs, or a trailing blank line left (platform: a CRLF file read as text)
# guards: awk -v turning the title's backslash into a tab, so the entry is never found (bit | platform: Windows paths in titles)
check "promote: a one-entry CRLF file, its title holding a backslash, keeps its header, its CRLF and no trailing blank line" "# Traps|1" "$(tr -d '\r' < "$T" | paste -sd'|')|$(crs "$T")"
printf "$bold" > "$T"
printf '%s\n' '' '### Dashed' "- Bites when: a $EM b" '- Instead: i' '- Why: w' '- Added: 2026-10-01' >> "$T"
gb="$(cat "$GV")"
TITLE='Dashed' capture trap promote CLAUDE_CONFIG_DIR="$CFG"
# guards: a dash copied into the machine-wide file, a dash line left unnamed, or a refusal without the Edit tool, so the
# rewrite runs sed -i and turns CRLF into LF (bit | contract: trap/SKILL.md step 5)
check "promote: refuses an em dash, names every dash line and only those, copies nothing" "non-ASCII separator outside a code span (an em dash, a middle dot, or any non-ASCII run with a space on each side): rewrite that sentence in the project entry with the Edit tool, never sed -i, which turns a CRLF file into LF (comma, colon or two sentences), then run promote.sh again once|$(tr -d '\r' < "$T" | grep -n "$EM" | sed "s|^\([0-9]*\):|  $TT/proj/.claude/work/traps.md:\1: |" | paste -sd'|')|$gb" "$(paste -sd'|' <<<"$out")|$(cat "$GV")"

# --- promote: copy, the same project re-shaped as shared
printf 'PEOPLE="shared"\n' > "$P/.claude/project.conf"
printf 'test@example.com tester Test Person\n' > "$P/.claude/work/owners.txt"
env_forget
printf "$bold" > "$T"
gb="$(cat "$GV")"; TITLE='Old trap' APPLIES=all capture trap promote CLAUDE_CONFIG_DIR="$CFG"; dup="$out"; gd="$(cat "$GV")"
printf '# Private traps\n' > "$GV"
TITLE='Old trap' APPLIES=all capture trap promote CLAUDE_CONFIG_DIR="$CFG"
# guards: a shared project's union-merged entry removed by the promote (contract: trap/SKILL.md step 5
# | platform: a union merge restores a line one side removed); or a title the global file already has promoted again, two
# entries every session reads (safety)
check "promote: a title already global refused, nothing copied; shared copies, the project entry stays, the global entry names the project" \
    "already in $GVP: '### Old trap'; nothing promoted (retire one, or retitle the project entry)|same|1|1|- Added: $today - from proj" \
    "$dup|$([[ "$gd" == "$gb" ]] && echo same || echo changed)|$(has "^copied to $GVP \(PEOPLE=shared: the project entry stays\)\$" "$out")|$(has '^### Old trap' "$(cat "$T")")|$(tail -n1 "$GV")"
tb="$(cat "$T")"
TITLE='Old trap' capture trap promote CLAUDE_CONFIG_DIR="$TMP/nocfg"
# guards: with no global file the entry is removed and written nowhere, or the refusal changes shape
# (safety | contract: trap/SKILL.md step 5)
check "promote: no global file refuses in one line, the project file untouched" "no global traps file here: nothing to promote to|$tb" "$out|$(cat "$T")"

# --- a family root (a .claude with no work/): shape.sh stops, append.sh writes nothing
FAM="$TMP/fam"; mkdir -p "$FAM/.claude" "$FAM/solo"; echo 'PEOPLE="solo"' > "$FAM/.claude/project.conf"
cd "$FAM" || exit 1
capture trap shape CLAUDE_CONFIG_DIR="$CFG"
# guards: shape.sh not calling env_guard, so a family root gains a work/ (bit)
check "shape: a family root stops, exit 1, no work/ created" "STOP: $(tp "$FAM/.claude") has no work/: a family root, not a project. cd into a project (one with its own .claude/work/), or set up a new project with its own .claude/work/|Report this line and ask; never cd on your own.|1|no" "$(paste -sd'|' <<<"$out")|$rc|$([[ -e "$FAM/.claude/work" ]] && echo yes || echo no)"
TITLE=T BITES=b INSTEAD=i WHY='Not reproduced: w' SLUG=t capture trap append
# guards: append creating a work/ or claiming success at a family root (bit | contract:
# trap/SKILL.md step 3 ends the turn on NOT APPENDED)
check "append: a family root is NOT APPENDED, exit 1, still no work/" "NOT APPENDED: $TT/fam/.claude/work does not exist|1|no" "$out|$rc|$([[ -e "$FAM/.claude/work" ]] && echo yes || echo no)"

# --- labels.sh runs no child process (PATH emptied), so a loaded machine cannot drop a label
printf '# Traps\n\n### First trap\n- Bites when: x\n- Instead: y\n- Why: z\n- Added: 2026-10-01\n' > "$TMP/plain.md"
printf '# Traps\r\n\r\n### <t>\r\n- **Bites when:**\r\n- **Do this instead:**\r\n- **Why:**\r\n- **Added:** <YYYY-MM-DD> - <slug>\r\n' > "$TMP/bold.md"
printf '# Traps\n' > "$TMP/bare.md"
# lb <people> <file> <scope>...: entry_labels for each triple in one process, the results joined by " / "
lb() { PATH=/nonexistent "$BASH" -c '. "$1"; shift; r=""; while (($# >= 3)); do PEOPLE="$1"; entry_labels "$2" "$3"; r+="${r:+ / }$L_BITES|$L_INSTEAD|$L_WHY|$L_ADDED|$L_SLUG"; shift 3; done; echo "$r"' _ "$ROOT_DIR/skills/trap/labels.sh" "$@" 2>&1; }
# guards: labels.sh forking a child, which a loaded Windows machine loses, leaving a label empty; or
# the slug rule for a template, the global file or PEOPLE=shared; or a file holding only its title,
# as /start's set-up writes it, giving entries with no labels (bit | platform: a child process lost on a loaded Windows machine)
check "labels: plain, bold CRLF template, global, shared; no child process" "- Bites when:|- Instead:|- Why:|- Added:|no / - **Bites when:**|- **Do this instead:**|- **Why:**|- **Added:**|yes / - Bites when:|- Instead:|- Why:|- Added:|yes / - Bites when:|- Instead:|- Why:|- Added:|yes / - Bites when:|- Instead:|- Why:|- Added:|no" "$(lb solo "$TMP/plain.md" project solo "$TMP/bold.md" project solo "$TMP/bold.md" global shared "$TMP/plain.md" project solo "$TMP/bare.md" project)"

summary
