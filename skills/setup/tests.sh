#!/usr/bin/env bash
# Tests for setup's apply.sh, state.sh and panels.sh in a fake HOME, and install.sh --settings
# applying what they wrote. Run through skills/test.sh.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
D="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="$(find_python)" || PY=""
# guards: a machine with no Python failing every settings check with an unrelated want/got
# (platform: the Windows Store python stub)
[[ -n "$PY" ]] || { check "a Python 3 to read the settings files" "found" "none on PATH"; summary; exit; }
H="$TMP/home" C="$TMP/clone" K="$TMP/home/.claude"
export HOME="$H" CLAUDE_CONFIG_DIR="$K"
# A clone with only what install.sh --settings reads, and no private/ folder until /setup makes one.
mkdir -p "$K/rules" "$TMP/desk/catalogue" "$C/hooks" "$C/skills" "$C/agents"
cp "$ROOT_DIR/install.sh" "$ROOT_DIR/settings.json" "$C/"
cp "$ROOT_DIR/hooks/lib.sh" "$ROOT_DIR/hooks/settings_merge.py" "$C/hooks/"; : > "$C/CLAUDE.md"
printf '# kept note\n' > "$K/rules/research-desk.md"
landing='- The desk opens landing pages only, never a direct link to a PDF.'
tpl="$TMP/rules.template.md"
# A clone without the desk skill: a stand-in holding the template's two fetch lines and the comment
# between them, which is all apply.sh reads of it.
cp "$ROOT_DIR/skills/research-desk/rules.template.md" "$tpl" 2>/dev/null || printf '%s\n' '## Fetching' '- The desk opens pages direct to the PDF where a direct link exists.' \
    '<!-- To open landing pages only, replace the line above with this one (/setup writes either):' "$landing" '-->' > "$tpl"
cp "$tpl" "$TMP/desk/rules.md"
printf 'Short and plain.\n' > "$TMP/style.md"
printf '{"permissions":{"allow":["Bash(kept)"]},"exampleKept":1}\n' > "$K/settings.json"
# The scripts find the clone from their own place, so they run as copies inside the fixture clone,
# a git repo with the allowlist .gitignore, as a user's clone is.
mkdir -p "$C/skills/trap" "$C/skills/research-desk" "$C/skills/email-draft" "$TMP/wp/.claude" && cp -r "$D" "$C/skills/" &&
    cp "$ROOT_DIR/skills/env-lib.sh" "$C/skills/" && cp "$ROOT_DIR/skills/trap/labels.sh" "$C/skills/trap/" &&
    cp "$tpl" "$C/skills/research-desk/rules.template.md"
cp "$ROOT_DIR/.gitignore" "$C/"; repo "$C"
D="$C/skills/setup"
printf '### Mine\n' > "$K/traps.local.md"
ap() { out="$(env "$@" bash "$D/apply.sh" 2>&1)"; rc=$?; }
inst() { (cd "$C" && bash install.sh --settings >/dev/null 2>&1); echo "$?"; }
live() {
    "$PY" -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8")); p=d.get("permissions",{})
print(d.get("theme"), d.get("cleanupPeriodDays"), p.get("defaultMode"), p.get("allow"), d.get("exampleKept"), "hooks" in d)' "$K/settings.json" | tr -d '\r'
}
first=(DESK="$TMP/desk" DESK_FETCH=landing AUTO_UPDATE=on STYLE_FROM="$TMP/style.md" PRIVATE=create WT_ROOT='~/wt' "SETTINGS=theme=\"light\"
permissions.defaultMode=acceptEdits
cleanupPeriodDays=90")
# pan <mode and names>...: the panels of each, one after the other
pan() { local a w; for a in "$@"; do read -ra w <<<"$a"; bash "$D/panels.sh" "${w[@]}" 2>&1; done; }
# pv <panels.sh output>: `<panels> <questions> ok`, or in place of ok the first panel, question or
# option list outside what AskUserQuestion takes, or the first label SKILL.md's tables do not map: a
# found path (~/...) and the options of the three style questions map whatever they say
pv() {
    printf '%s\n' "$1" | "$PY" -c 'import json, sys
n = q = 0; bad = ""
sys.stdin.reconfigure(encoding="utf-8")
skill = open(sys.argv[1], encoding="utf-8").read()
for b in sys.stdin.read().split("\n\n"):
    if not b.strip(): continue
    head, _, body = b.strip().partition("\n")
    try: qs = json.loads(body)["questions"]
    except Exception: bad = bad or "not JSON under: " + head; continue
    n += 1; q += len(qs)
    if not head.startswith("panel ") or not 1 <= len(qs) <= 4: bad = bad or "questions: " + head
    for x in qs:
        o = x.get("options", [])
        if sorted(x) != ["header", "multiSelect", "options", "question"] or not x["question"] or not 0 < len(x["header"]) <= 12 or x["multiSelect"] is not False:
            bad = bad or "question: " + str(x.get("header"))
        if not 2 <= len(o) <= 4 or o[0].get("label") != "Leave as it is (Recommended)" or any(sorted(i) != ["description", "label"] or not i["label"] or not i["description"] for i in o):
            bad = bad or "options: " + str(x.get("header"))
        for i in o:
            if x["header"] not in ("Tone", "Greeting", "Sign-off") and not i["label"].startswith("~/") and i["label"] not in skill:
                bad = bad or "label not in SKILL.md: " + i["label"]
print(n, q, bad or "ok")' "$D/SKILL.md" | tr -d '\r'
}
w0="$(pan what "values desk-existing desk-new fetch style style-file" push "settings all")"

ap DRY_RUN=1 "${first[@]}"
# guards: DRY_RUN writing anyway, a file or a folder, where the skill falls back to it after a
# refused write and the user expects nothing written (safety)
check "dry run: every file, folder and the marker shown, nothing written" "11|0|# kept note|1" \
    "$(has '^would write: ' "$out")|$(for f in "$K/setup-settings.json" "$K/auto-update" "$K/email-style.md" "$K/worktrees-root" "$H/wt" "$C/private"; do [[ -e "$f" ]] && echo "$f"; done | grep -c .)|$(cat "$K/rules/research-desk.md")|$(grep -cxF -- "$landing" "$TMP/desk/rules.md")"

ap "${first[@]}"; a1="$out|$rc"; i1="$(inst)"
p1="$(cd "$C/private" && find . | sort | paste -sd' ')|$(cat "$C/private/traps.md")|$(git -C "$C" status --porcelain -- private | paste -sd' ')"
wt1="$(cat "$K/worktrees-root")|$(unset CLAUDE_DIR; claude_resolve "$TMP/wp"; load_conf; [[ -d "$H/wt" ]] && echo "$WORKTREES_ROOT")"
st="$(bash "$D/state.sh" 2>&1)" cr=$'\r'
# guards: the files the other scripts read (contract: research-desk/desk.sh, where it exists, reads the desk: line,
# hooks/pull_main.sh the marker, install.sh the setup-settings.json layer, valid JSON with null
# meaning remove) written wrong or with CRs, the user's other rule lines dropped, a chosen key not
# applied, or the live allow rules and an unchosen key lost at the merge (safety); state.sh, which
# the rerun starts from, showing what the files hold; the desk's browser rule line swapped while
# its commented alternative stays (contract: the rules.md the desk reads first)
check "first answers: desk line kept beside the note, style, marker, settings layer applied by install, the desk's browser rule; state shows them" \
    "0|# kept note+desk: $TMP/desk|Short and plain.|marker|0|{+  \"cleanupPeriodDays\": 90,+  \"permissions\": {+    \"defaultMode\": \"acceptEdits\"+  },+  \"theme\": \"light\"+}|0|light 90 acceptEdits ['Bash(kept)'] 1 True|1|1|1|2|0|1" \
    "${a1##*|}|$(paste -sd+ "$K/rules/research-desk.md")|$(cat "$K/email-style.md")|$([[ -e "$K/auto-update" ]] && echo marker)|$(grep -cU "$cr" "$K/setup-settings.json")|$(paste -sd+ "$K/setup-settings.json")|$i1|$(live)|$(has "^desk: $TMP/desk " "$st")|$(has '^  theme="light"$' "$st")|$(has '^install: bash ".*/install.sh" --settings$' "$st")|$(grep -cxF -- "$landing" "$TMP/desk/rules.md")|$(grep -c 'direct to the PDF' "$TMP/desk/rules.md")|$(has '^desk fetch: landing ' "$st")"

mkdir -p "$H/Papers/catalogue" "$H/Notes" "$C/skills/sub" "$C/skills/orchestrate" "$C/skills/cleanup-worktrees"; : > "$H/Papers/rules.md"; : > "$H/Notes/my-email-style.md"
w1="$(pan what "values desk-existing style-file" "settings appearance")"
# guards: a panel the session passes on as printed being refused: no JSON, more than four questions,
# a header over 12 characters, fewer than two or more than four options, a first option that is not
# the leave one; or a question naming a value the files do not hold, or no desk folder or style file
# found on the machine (contract: AskUserQuestion's input, skills/setup/SKILL.md passes each panel as
# printed); an option label that SKILL.md's tables do not map to a variable (contract: the tables of
# skills/setup/SKILL.md). One panels.sh run per mode, since each prints its own panels, and three
# more once answers are saved; the worktree question naming a worktree skill the clone lacks, or not
# all three where it has them
check "panels: each one parses within AskUserQuestion's limits and carries only labels SKILL.md maps, before any answer and after; the questions name the current values, and a desk folder and a style file found under the home folder" \
    "8 26 ok|1|1|1|1|1|4 10 ok|1|1|1|1|1|1" \
    "$(pv "$w0")|$(has '"label": "36500"' "$w0")|$(has '\(now: on\)\. Which do you want' "$w1")|$(has '\(now: none\)\. What should happen with the desk' "$w0")|$(has 'where the git worktrees of every project that sets no WORKTREES of its own are kept \(now: beside each checkout, \.\./<project>-worktrees\)\. Where should they go' "$w0")|$(has '\(now: none\)\. Keep one in this clone' "$w0")|$(pv "$w1")|$(has "\(now: $TMP/desk\)\. What should happen with the desk" "$w1")|$(has 'now: \\"light\\" chosen here' "$w1")|$(has '"label": "~/Papers"' "$w1")|$(has 'where /sub, /orchestrate and /cleanup-worktrees keep the git worktrees of every project that sets no WORKTREES of its own \(now: ~/wt, one folder per project\)\. Where should they go' "$w1")|$(has 'private \(holds: settings.json traps.md test-notes.md rules/; missing: none\)\)\. Keep one in this clone' "$w1")|$(has '"label": "~/Notes/my-email-style.md"' "$w1")"

ap DESK="$TMP/desk" DESK_FETCH=landing; same="$out|$rc"
mkdir -p "$TMP/olddesk"; printf '## Fetching\n- The desk opens pages in the browser, direct to the PDF\n' > "$TMP/olddesk/rules.md"
ap DESK="$TMP/olddesk" DESK_FETCH=direct
# guards: a rerun with the same browser answer rewriting the desk's rules.md, or a rules.md without
# either line /setup writes edited anyway or the desk: line moved to that desk (safety: the rules
# the desk keeps are changed only where their line is known)
check "desk browser rule: the same answer again changes nothing; a rules.md without the line refused, nothing written" \
    "2|0|1|1|desk: $TMP/desk|- The desk opens pages in the browser, direct to the PDF" \
    "$(grep -c '^unchanged: ' <<<"$same")|${same##*|}|$rc|$(has '^NOT WRITTEN: DESK_FETCH: .* holds neither fetch line' "$out")|$(grep '^desk:' "$K/rules/research-desk.md")|$(sed -n 2p "$TMP/olddesk/rules.md")"

ap AUTO_UPDATE=off DESK_FETCH=direct "SETTINGS=theme=\"dark\"
permissions.allow=[\"Bash(*)\"]"
# guards: an allow rule smuggled into the settings layer, or a refused answer leaving the other
# answers half written (safety: permissions.allow is the user's alone)
check "refused: an allow rule in SETTINGS stops every write" "1|1|marker|1|2" \
    "$rc|$(has '^NOT WRITTEN: permissions.allow ' "$out")|$([[ -e "$K/auto-update" ]] && echo marker)|$(grep -c '"light"' "$K/setup-settings.json")|$(grep -cxF -- "$landing" "$TMP/desk/rules.md")"

# A desk folder named with a backslash (a nested folder on Git Bash) under a home named with an &.
mkdir -p "$TMP/h&me"'/d\tesk/catalogue'; ap HOME="$TMP/h&me" DESK='~/d\tesk'; bs="$rc|$(grep '^desk:' "$K/rules/research-desk.md")"
ap DESK=none AUTO_UPDATE=off WT_ROOT=default "SETTINGS=theme=null
cleanupPeriodDays=60"; i2="$(inst)"; wt2="$([[ -e "$K/worktrees-root" ]] && echo kept || echo gone)"
# guards: a rerun that cannot change or take back an answer: a key set back to default left in the
# live file (contract: the null that hooks/settings_merge.py removes), the marker or desk line kept,
# or a key the rerun did not name lost; or a desk typed as a Windows path written with its
# backslashes read as escapes, or one under ~/ refused where the home folder's name holds an &
# (platform: backslash paths and Windows user names; one more apply.sh run, since no other answer
# holds either character)
check "rerun: desk line and marker removed, theme back to default and gone from the live file, the rest kept" \
    "0|# kept note|none|null|0|None 60 acceptEdits ['Bash(kept)'] 1 True|0|desk: ~/d\\tesk" \
    "$rc|$(cat "$K/rules/research-desk.md")|$([[ -e "$K/auto-update" ]] && echo marker || echo none)|$("$PY" -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["theme"]))' "$K/setup-settings.json" | tr -d '\r')|$i2|$(live)|$bs"

K2="$TMP/cfg2"; cp "$K/settings.json" "$TMP/k1"
ap CLAUDE_CONFIG_DIR="$K2" 'SETTINGS=theme="dark"'
printf 'rel/wt \n' > "$K2/worktrees-root"
s2="$(CLAUDE_CONFIG_DIR="$K2" bash "$D/state.sh" 2>&1)"; l="$(sed -n 's/^install: //p' <<<"$s2")"
i3="$(cd "$TMP" && env -u CLAUDE_CONFIG_DIR bash -c "$l" >/dev/null 2>&1; echo "$?")"
# guards: /setup under a config dir other than ~/.claude writing choices that the printed install
# command, run in a plain Git Bash without CLAUDE_CONFIG_DIR, merges into ~/.claude instead
# (safety: the wrong live settings.json rewritten; contract: install.sh reads the config dir's layer)
check "other config dir: the printed install command applies the choices there, ~/.claude untouched" \
    "0|0|dark|same" \
    "$rc|$i3|$("$PY" -c 'import json,sys; print(json.load(open(sys.argv[1]))["theme"])' "$K2/settings.json" 2>&1 | tr -d '\r')|$(cmp -s "$TMP/k1" "$K/settings.json" && echo same)"

printf '{"exampleKept":2}\n' > "$C/private/settings.json"
ap PRIVATE=create; p2="$rc|$(has '^wrote: ' "$out")|$(has '^unchanged: ' "$out")"; i4="$(inst)"
: > "$H/afile"; ap AUTO_UPDATE=on WT_ROOT='~/afile/sub'
# guards: a create answer of /setup only recorded: a part of private/ or the worktree folder not
# made, or the root not where the hooks read it or still there after the default answer (contract:
# hooks/lib.sh reads <config dir>/worktrees-root, install.sh layers private/settings.json); state.sh
# naming as the root a line the hooks do not use; the user's own global traps no longer read once
# private/ exists; an ignore file written into private/, under which an update could write over the
# user's files unseen, or a second run writing over a file the user changed; a root that cannot be
# made saved anyway, with the other answers written (safety). Two apply.sh runs: the second run and
# the refused root each need one. The clone that holds the public list shows its private/ as
# untracked; a public clone's .gitignore ignores it, and no release ships a path under it.
pst="?? private/"; [[ -f "$ROOT_DIR/private/public-files.txt" ]] || pst=""
check "private folder and worktree root: the parts made, untracked and with no ignore file, and reported, the root made, read by lib.sh and removed again, a line that is no root reported as not used; a second run writes nothing, and a root under a file is refused with nothing written" \
    ". ./rules ./rules/.gitkeep ./settings.json ./test-notes.md ./traps.md|### Mine|$pst|1|1|~/wt|$H/wt/wp|gone|1|0|0|4|0|None 60 acceptEdits ['Bash(kept)'] 2 True|1|1|none|none" \
    "$p1|$(has '^private folder: .* \(holds: settings.json traps.md test-notes.md rules/; missing: none\)$' "$st")|$(has '^worktree root: ~/wt \(in [^;]*\)$' "$st")|$wt1|$wt2|$(has "^worktree root: beside each checkout.* \(not used: .*'rel/wt'" "$s2")|$p2|$i4|$(live)|$rc|$(has '^NOT WRITTEN: WT_ROOT: ~/afile/sub cannot be made: ' "$out")|$([[ -e "$K/auto-update" ]] && echo marker || echo none)|$([[ -e "$K/worktrees-root" ]] && echo root || echo none)"

mv "$C/skills/research-desk" "$C/skills/email-draft" "$C/skills/orchestrate" "$C/skills/cleanup-worktrees" "$TMP/"
w2="$(pan what)"; v2="$(pan "values desk-new" push "values style")"; s3="$(bash "$D/state.sh" 2>&1)"
ap DESK="$TMP/desk"; a3="$rc|$(has '^NOT WRITTEN: DESK and DESK_FETCH need ' "$out")"; ap STYLE_FROM="$TMP/style.md"
# guards: a clone without the desk or email skill asked about them, or writing for them, a question
# that names a missing command or misses the verb of one (contract: a clone may ship without either
# skill, and its panels pass as printed); one more case, since every case above needs both folders
check "without skills/research-desk/ and skills/email-draft/: no desk or style question, line or write; the worktree question names only /sub, the one worktree skill left" \
    "1 4 ok|panel 1 of 1: what (updates settings private worktrees)|3|0|1|1|1|1" \
    "$(pv "$w2")|$(grep '^panel ' <<<"$w2")|$(grep -c '^NOT A PANEL: ' <<<"$v2")|$(grep -cE '^(desk|email style)' <<<"$s3")|${a3%%|*}|${a3##*|}|$(has '^NOT WRITTEN: STYLE_FROM needs ' "$out")|$(has 'where /sub keeps the git worktrees of every project that sets no WORKTREES of its own \(now' "$w2")"

summary
