#!/usr/bin/env bash
# install.sh in fake HOMEs: link layout, synced move, settings merge, idempotence, uninstall. Run through skills/test.sh.
. "$(dirname "${BASH_SOURCE[0]}")/../../skills/test-lib.sh"
# install.sh works in CLAUDE_CONFIG_DIR when it is set; every case names its own.
unset CLAUDE_CONFIG_DIR
T="$TMP"
FH="$T/home"; REPO="$FH/Claude"; DOT="$FH/.claude"
mkdir -p "$REPO" "$DOT/skills/synced/app-skill" "$DOT/projects/x" "$DOT/hooks" "$DOT/rules"
echo "machine rule" > "$DOT/rules/x.md"
# The clone's untracked skills/synced stays out: install.sh moves the app's own there.
for e in "$ROOT_DIR"/* "$ROOT_DIR"/.[!.]* "$ROOT_DIR"/skills/*; do
    case "${e#"$ROOT_DIR"/}" in .git|.claude|'.[!.]*'|skills|skills/synced) continue ;; esac
    d="$REPO/${e#"$ROOT_DIR"/}"; mkdir -p "${d%/*}" && cp -r "$e" "$d"
done
# install.sh needs a repo for core.hooksPath and its .gitignore for synced; the copy is never committed.
repo "$REPO" >/dev/null
# The clone's rules: x.md and dang.md meet the machine's file and the user's dangling link of those
# names, again.md meets the link the clone left from an earlier place, gone.md leaves before the second run.
rm -rf "$REPO/private/rules"; mkdir -p "$REPO/private/rules" "$T/other/private/rules" "$T/old/private/rules"
for r in x shared gone dang again; do echo "clone rule $r" > "$REPO/private/rules/$r.md"; done
# The user's own links: into another clone, into this one under another name, and to nowhere.
echo "other clone" > "$T/other/private/rules/other.md"; : > "$T/nowhere.md"; : > "$T/old/private/rules/again.md"
link "$T/other/private/rules/other.md" "$DOT/rules/other.md"; link "$REPO/private/rules/shared.md" "$DOT/rules/alias.md"
link "$T/nowhere.md" "$DOT/rules/dang.md"; link "$T/old/private/rules/again.md" "$DOT/rules/again.md"; rm -rf "$T/nowhere.md" "$T/old"
# rules_in <config dir>: the names in its rules/, on one line.
rules_in(){ ls -A "$1/rules" 2>/dev/null | tr '\n' ' '; }
echo "app managed" > "$DOT/skills/synced/app-skill/SKILL.md"
echo '{"model":"old","permissions":{"allow":["Bash(x)"]},"appKey":1,"gone":1,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"bash ~/.claude/hooks/session_start.sh"}]}]}}' > "$DOT/settings.json"
echo '{"gone":null}' > "$DOT/setup-settings.json"
PY="$(find_python)"
# js <file> <python expression over d, the parsed file>: prints the expression's value.
js(){ "$PY" -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8")); print(eval(sys.argv[2]))' "$1" "$2" | tr -d '\r'; }
# over <file>...: the files that exist laid over each other by top-level key, as sorted JSON.
over(){ "$PY" -c 'import json,sys,os; r={}
for p in sys.argv[1:]:
    if os.path.exists(p): r.update(json.load(open(p,encoding="utf-8")))
print(json.dumps(r,sort_keys=True))' "$@" | tr -d '\r'; }
# shown <output> <failed parts>: the install output, indented, when a check on it failed.
shown(){ [[ -z "$2" ]] || sed 's/^/  | /' <<<"$1"; }
want="$(over "$REPO/settings.json" "$REPO/private/settings.json")"
echo "old hook" > "$DOT/hooks/old.sh"
echo "old rules" > "$DOT/CLAUDE.md"

out="$(cd "$REPO" && HOME="$FH" bash install.sh 2>&1)"
f=""
[[ -L "$DOT/hooks" && "$(cd "$DOT/hooks" && pwd -P)" == "$(cd "$REPO/hooks" && pwd -P)" ]] || f+=" hooks"
[[ -L "$DOT/skills" && -f "$DOT/skills/synced/app-skill/SKILL.md" ]] || f+=" skills"
[[ -f "$REPO/skills/synced/app-skill/SKILL.md" ]] || f+=" synced-moved"
git -C "$REPO" check-ignore -q skills/synced/app-skill/SKILL.md || f+=" synced-ignored"
git -C "$REPO" check-ignore -q skills/.trash/app-skill/SKILL.md || f+=" trash-not-ignored"
# The clone that holds the public list does not ignore its own private/; a public clone's .gitignore does.
if [[ -f "$ROOT_DIR/private/public-files.txt" ]]; then ! git -C "$REPO" check-ignore -q private/traps.md || f+=" private-ignored"
else git -C "$REPO" check-ignore -q private/traps.md || f+=" private-not-ignored"; fi
[[ -L "$DOT/CLAUDE.md" && -f "$DOT/CLAUDE.md.pre-global" ]] || f+=" CLAUDE.md"
[[ -f "$DOT/hooks.pre-global/old.sh" ]] || f+=" hooks-aside"
[[ -L "$DOT/agents" || ! -d "$REPO/agents" ]] || f+=" agents"
[[ -d "$DOT/projects/x" ]] || f+=" app-dirs"
[[ ! -L "$DOT/rules" && "$(cat "$DOT/rules/x.md")" == "machine rule" ]] || f+=" machine-rules"
[[ "$(rules_in "$DOT")" == "again.md alias.md dang.md gone.md other.md shared.md x.md " && "$DOT/rules/shared.md" -ef "$REPO/private/rules/shared.md" ]] || f+=" clone-rules"
[[ "$DOT/rules/again.md" -ef "$REPO/private/rules/again.md" && -L "$DOT/rules/dang.md" && ! -e "$DOT/rules/dang.md" ]] || f+=" dangling-links"
[[ "$(git -C "$REPO" config core.hooksPath)" == "githooks" ]] || f+=" hooksPath"
# guards: the link layout breaks, the user's files or machine rules/ are not left in place, a
# private/rules/ file is not linked or replaces the machine's file or the user's dangling link of
# its name, the link a moved clone left is not made again, or
# core.hooksPath (the pre-commit that refuses machine keys) is unset (safety: install.sh's header promises it reversible);
# or the clone that holds the public list hides its private/traps.md, so its global traps never reach another machine (bit);
# or a public clone's .gitignore leaves private/ un-ignored, so git add -A commits a user's own (safety);
# or .gitignore leaves skills/.trash/, which the app writes through the link, un-ignored, so git add skills commits it (safety)
check "first run: links, synced moved and ignored, private/ not ignored here and ignored in a public clone, old files aside, app dirs and the machine's rules untouched, private/rules linked, hooksPath" "" "$f"; shown "$out" "$f"
f=""
grep -q 'Bash(x)' "$DOT/settings.json" && [[ ! -f "$DOT/settings.json.pre-global" ]] || f+=" overwritten"
grep -q "left alone" <<< "$out" || f+=" drift-unreported"
# guards: the user's own settings.json overwritten by a plain install (bit; safety)
check "existing settings.json left alone, drift reported" "" "$f"
(cd "$REPO" && HOME="$FH" bash install.sh --settings >/dev/null 2>&1)
f=""
[[ ! -L "$DOT/settings.json" ]] || f+=" link"
[[ "$(js "$DOT/settings.json" 'd["permissions"]["allow"], d["appKey"], "gone" in d')" == "(['Bash(x)'], 1, False)" ]] || f+=" live-keys"
[[ "$(js "$DOT/settings.json" 'json.dumps(d["hooks"],sort_keys=True)')" == "$(js "$REPO/settings.json" 'json.dumps(d["hooks"],sort_keys=True)')" ]] || f+=" hooks-not-replaced-whole"
[[ ! -f "$REPO/private/settings.json" ]] || [[ "$(js "$DOT/settings.json" 'd["model"], d["permissions"].get("defaultMode")')" == "$(js "$REPO/private/settings.json" 'd["model"], d["permissions"].get("defaultMode")')" ]] || f+=" private-not-set"
grep -qs 'Bash(x)' "$DOT/settings.json.pre-global" || f+=" previous-lost"
# guards: --settings drops the machine's allow rules or an app-written key, keeps a stale hook,
# ignores a null, or loses the previous file (bit; safety)
check "--settings merges: allow rules and app key kept, stale hook gone, null key removed, private keys set, previous kept as pre-global" "" "$f"
cp "$DOT/settings.json.pre-global" "$T/pg1"; echo '{"model":"edited"}' > "$DOT/settings.json"
(cd "$REPO" && HOME="$FH" bash install.sh --settings >/dev/null 2>&1)
f=""
cmp -s "$T/pg1" "$DOT/settings.json.pre-global" || f+=" first-backup-overwritten"
grep -qs edited "$DOT/settings.json.pre-global.1" || f+=" second-previous-lost"
[[ "$(js "$DOT/settings.json" 'json.dumps(d,sort_keys=True)')" == "$(over "$DOT/settings.json.pre-global.1" "$REPO/settings.json" "$REPO/private/settings.json")" ]] || f+=" not-merged"
cp "$DOT/settings.json" "$T/s1"
out1="$(cd "$REPO" && HOME="$FH" bash install.sh --settings 2>&1)"
cmp -s "$T/s1" "$DOT/settings.json" || f+=" rerun-changed-it"
[[ ! -e "$DOT/settings.json.pre-global.2" ]] || f+=" rerun-took-a-backup"
grep -q 'settings.json unchanged' <<< "$out1" || f+=" rerun-not-reported"
# guards: a second --settings run overwrites the only copy of the pre-install settings, or a run with
# nothing to change rewrites the file or takes a backup (bit; safety: install.sh's header promises it idempotent)
check "second --settings keeps the first pre-global and numbers the next; a third changes nothing" "" "$f"
cat > "$REPO/hooks/zz_probe.sh" <<'EOF'
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"; global="$(cd "$HOME/.claude/hooks" && pwd -P)"
[[ "$here" == "$global" ]] && echo SAME || echo DIFF
EOF
# guards: a script run through the ~/.claude/hooks link resolves as not global, so lib.sh's
# skip-guard misfires (platform: ln -s under Git Bash makes a native link only with winsymlinks)
check "skip-guard compares physical paths through the hooks link" SAME "$(HOME="$FH" bash "$DOT/hooks/zz_probe.sh")"
rm -f "$REPO/hooks/zz_probe.sh"
rm -f "$DOT/settings.json" "$REPO/private/rules/gone.md"
out2="$(cd "$REPO" && HOME="$FH" bash install.sh 2>&1)"
f=""
grep -q "linked hooks" <<< "$out2" || f+=" not-linked"
! grep -q "moved" <<< "$out2" || f+=" moved-again"
[[ -f "$DOT/settings.json" && "$(js "$DOT/settings.json" 'json.dumps(d,sort_keys=True)')" == "$want" ]] || f+=" not-seeded"
[[ "$(rules_in "$DOT")" == "again.md alias.md dang.md other.md shared.md x.md " && "$(cat "$DOT/rules/x.md")" == "machine rule" ]] || f+=" rules"
# guards: a second run moves things again, a missing settings.json is not seeded, or a rule that
# left private/rules/ stays linked (safety: install.sh's header promises it idempotent)
check "second run idempotent, missing settings.json seeded, the link of a removed rule gone" "" "$f"; shown "$out2" "$f"
# What the app wrote since the install: uninstall must keep it beside the restored file.
echo '{"model":"app-wrote"}' > "$DOT/settings.json"
out3="$(cd "$REPO" && HOME="$FH" bash install.sh --uninstall 2>&1)"
f=""
[[ ! -L "$DOT/hooks" && -f "$DOT/hooks/old.sh" ]] || f+=" hooks"
[[ ! -L "$DOT/CLAUDE.md" && "$(cat "$DOT/CLAUDE.md")" == "old rules" ]] || f+=" CLAUDE.md"
[[ -f "$DOT/skills/synced/app-skill/SKILL.md" && ! -e "$REPO/skills/synced" ]] || f+=" synced"
grep -q 'Bash(x)' "$DOT/settings.json" || f+=" settings"
grep -qs app-wrote "$DOT/settings.json.pre-uninstall" || f+=" live-settings-lost"
[[ ! -e "$DOT/agents" ]] || f+=" agents"
[[ "$(cat "$DOT/rules/x.md")" == "machine rule" ]] || f+=" machine-rules"
[[ "$(rules_in "$DOT")" == "alias.md dang.md other.md x.md " && -e "$DOT/rules/other.md" && -L "$DOT/rules/alias.md" ]] || f+=" rules-links"
grep -qxF "left in ~/.claude/rules/, which Claude Code still loads: alias.md, other.md, x.md (your own, or written by a skill)" <<<"$out3" || f+=" rules-left-unnamed"
# An ln that fails for a rule alone: the reinstall then has rules it cannot link.
mkdir -p "$T/rbin"; printf '#!/bin/sh\ncase "$*" in */private/rules/*) exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v ln)" > "$T/rbin/ln"; chmod +x "$T/rbin/ln"
(cd "$REPO" && PATH="$T/rbin:$PATH" HOME="$FH" bash install.sh >/dev/null 2>&1) && f+=" unlinked-rule-exit-0"
[[ -L "$DOT/skills" && -f "$DOT/skills/synced/app-skill/SKILL.md" ]] || f+=" reinstall"
# guards: --uninstall loses the user's hooks, rules, machine-local rules/, app skills or settings
# (one that names a hook of the repo's name included), leaves a private/rules/ link or removes a link of the user's own in rules/ (into another clone,
# or into this one under another name), leaves state that blocks the next install, or an install
# that could not link a rule exits 0 (safety: install.sh's header promises it reversible), or
# uninstall does not name the rules files it leaves, which every session still loads (safety)
check "uninstall restores hooks, CLAUDE.md, synced and settings.json, removes agents; a reinstall works" "" "$f"; shown "$out3" "$f"
# A second HOME, with a space in its path, where install seeds settings.json itself.
FH2="$T/with space"; mkdir -p "$FH2"; cp -r "$REPO" "$FH2/Claude"; rm -rf "$FH2/Claude/private/rules" "$FH2/Claude/agents" "$FH2/Claude/skills/add-skill"
mkdir -p "$FH2/.claude/skills/mine"; : > "$FH2/.claude/skills/mine/SKILL.md"
# A link of the user's own, to a file outside HOME.
echo "linked rules" > "$T/mine.md"; link "$T/mine.md" "$FH2/.claude/CLAUDE.md"
f=""
out4="$(cd "$FH2/Claude" && HOME="$FH2" bash install.sh 2>&1)" || f+=" install-exit"
grep -q '^parked your own skills in .*: mine (Claude no longer sees them)$' <<<"$out4" || f+=" parked-line"
[[ "$(cd "$FH2" && ls -A | tr '\n' ' ')" == ".claude Claude " ]] || f+=" wrote-outside-.claude"
[[ ! -e "$FH2/.claude/rules" ]] || f+=" rules-made"
[[ ! -e "$FH2/.claude/agents" ]] || f+=" agents-made"
# A hook the user added to the seed (through /hooks), then a setup-settings.json change merged in,
# which replaces the hooks key whole.
"$PY" -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["hooks"]["Stop"]=[{"hooks":[{"type":"command","command":"user-hook"}]}]; json.dump(d,open(p,"w"))' "$FH2/.claude/settings.json"
echo '{"zzProbe":1}' > "$FH2/.claude/setup-settings.json"
out4+=$'\n'"$(cd "$FH2/Claude" && HOME="$FH2" bash install.sh --settings 2>&1)"
[[ ! -e "$FH2/.claude/settings.json.pre-global" ]] || f+=" seed-kept-as-pre-global"
grep -qs user-hook "$FH2/.claude/settings.json.pre-merge" || f+=" user-hook-lost"
# What the app wrote into the seed since (a /model change).
"$PY" -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["model"]="app-wrote"; json.dump(d,open(p,"w"))' "$FH2/.claude/settings.json"
# First with a cp that cannot write the copy: the edited seed and its marker must stay.
mkdir -p "$T/cpbin"; printf '#!/bin/sh\ncase "$*" in *pre-uninstall*) exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$T/cpbin/cp"; chmod +x "$T/cpbin/cp"
(cd "$FH2/Claude" && PATH="$T/cpbin:$PATH" HOME="$FH2" bash install.sh --uninstall >/dev/null 2>&1) && f+=" failed-copy-exit-0"
grep -qs app-wrote "$FH2/.claude/settings.json" && [[ -f "$FH2/.claude/settings.json.seeded" ]] || f+=" failed-copy-removed-it"
out4+=$'\n'"$(cd "$FH2/Claude" && HOME="$FH2" bash install.sh --uninstall 2>&1)"
[[ "$(ls -A "$FH2/.claude" | tr '\n' ' ')" == "CLAUDE.md settings.json.pre-merge settings.json.pre-uninstall setup-settings.json skills " ]] || f+=" seeded-settings-left"
[[ -L "$FH2/.claude/CLAUDE.md" && "$FH2/.claude/CLAUDE.md" -ef "$T/mine.md" ]] || f+=" own-link-lost"
[[ -f "$FH2/.claude/skills/mine/SKILL.md" && -d "$FH2/.claude/skills/synced" ]] || f+=" own-skills-not-merged-back"
grep -qs app-wrote "$FH2/.claude/settings.json.pre-uninstall" || f+=" edit-lost"
grep -q '^left ~/.claude/settings.json.pre-merge in place: ' <<<"$out4" || f+=" pre-merge-unnamed"
# guards: uninstall leaves the settings.json install seeded, edited or not, or --settings keeps that
# seed as the .pre-global uninstall puts back, so every session runs hooks that are gone (safety; the
# --settings run is the one way the seed reaches .pre-global), or --settings drops a hook the user
# added to the seed, or uninstall loses the edit, also when its copy fails (safety; the failed-copy
# uninstall is its own run), or install removes a link of the user's own where it should keep it
# aside, or a second uninstall removes it once it is back, or uninstall drops the user's own skills
# when it merges the folder kept aside into the one synced went back to (safety), or leaves the
# .pre-merge unnamed, the one copy of the user's edits it never puts back (safety), or install writes in HOME outside
# ~/.claude, or makes rules/ for a clone with no private/rules/ (bit;
# safety: install.sh's header promises it reversible), or fails, links agents/ or names /add-skill in
# a clone without them (contract: a clone may ship without agents/ or the add-skill skill)
check "uninstall removes the seeded settings.json; install writes nothing in HOME but ~/.claude, and no rules/ or agents/ link or /add-skill hint where the clone has none" "" "$f"; shown "$out4" "$f"
# A third HOME where every link fails: an `ln` that exits 1, first on PATH.
FH3="$T/nolink"; mkdir -p "$FH3/.claude/hooks" "$T/bin"; cp -r "$REPO" "$FH3/Claude"
echo "old hook" > "$FH3/.claude/hooks/old.sh"
printf '#!/bin/sh\nexit 1\n' > "$T/bin/ln"; chmod +x "$T/bin/ln"
out5="$(cd "$FH3/Claude" && PATH="$T/bin:$PATH" HOME="$FH3" bash install.sh 2>&1)"; rc5=$?
f=""
[[ $rc5 -ne 0 ]] || f+=" exit-0"
[[ ! -L "$FH3/.claude/hooks" && -f "$FH3/.claude/hooks/old.sh" ]] || f+=" hooks-not-put-back"
[[ ! -e "$FH3/.claude/hooks.pre-global" ]] || f+=" aside-left"
[[ ! -e "$FH3/.claude/settings.json" ]] || f+=" settings-seeded"
grep -q "stopped: could not link" <<< "$out5" || f+=" not-reported"
! is_windows || grep -q "stopped: could not link.*Developer Mode on, or Git Bash run as administrator" <<< "$out5" || f+=" no-windows-hint"
# guards: a failed link leaves ~/.claude/hooks missing behind an exit 0, so the guard silently stops
# running (bit; safety); on Windows the stop line names no cause, where Developer Mode or an
# elevated shell is the usual one (platform)
check "a failed link puts the old entry back, seeds no settings and exits non-zero" "" "$f"; shown "$out5" "$f"
# A fourth HOME with no Python: every interpreter install.sh probes exits 1, first on PATH.
FH4="$T/nopy"; mkdir -p "$FH4/.claude" "$T/nopybin"; cp -r "$REPO" "$FH4/Claude"
for c in python3 python py; do printf '#!/bin/sh\nexit 1\n' > "$T/nopybin/$c"; chmod +x "$T/nopybin/$c"; done
echo '{"permissions":{"allow":["Bash(x)"]}}' > "$FH4/.claude/settings.json"; cp "$FH4/.claude/settings.json" "$T/np"
np(){ (cd "$FH4/Claude" && PATH="$T/nopybin:$PATH" HOME="$FH4" bash install.sh "$@" >/dev/null 2>&1); echo $?; }
f=""
[[ "$(np)" == 0 ]] || f+=" plain-install-failed"
[[ "$(np --settings)" != 0 ]] || f+=" settings-exit-0"
cmp -s "$T/np" "$FH4/.claude/settings.json" || f+=" live-changed"
[[ ! -e "$FH4/.claude/settings.json.pre-global" ]] || f+=" backup-taken"
np --uninstall >/dev/null; cmp -s "$T/np" "$FH4/.claude/settings.json" || f+=" uninstall-moved-it"
rm -f "$FH4/.claude/settings.json"
[[ "$(np)" != 0 && ! -e "$FH4/.claude/settings.json" ]] || f+=" seeded-or-exit-0"
# guards: without Python the merge cannot run, so --settings, the seed or uninstall must leave the
# live file as it is and say so, while a plain install still works (safety: a user without Python)
check "without Python: plain install works, --settings, the seed and uninstall leave settings.json alone, the first two exit non-zero" "" "$f"
# A fifth HOME holding an install made with CLAUDE_CONFIG_DIR unset, and config dirs other than it.
FH5="$T/cfgdir"; R5="$FH5/Claude"; ALT="$T/alt"; CPY="$T/copy"
mkdir -p "$FH5" "$CPY/hooks"; cp -r "$REPO" "$R5"; : > "$CPY/install.sh"; : > "$CPY/project.conf.example"
(cd "$R5" && HOME="$FH5" bash install.sh >/dev/null 2>&1); git -C "$R5" config --unset core.hooksPath
snap(){ (cd "$1" && find . -printf '%y %p %l\n' | sort; find . -type f -print0 | sort -z | xargs -0 cksum) | tr -d '\r'; }
s5="$(snap "$FH5")"; s5h="$(snap "$FH5/.claude")"; sc="$(snap "$CPY")"
# cc <CLAUDE_CONFIG_DIR> <args>: install.sh in the fifth HOME; its output in $o, its status in $rc.
cc(){ local d="$1"; shift; o="$(cd "$R5" && HOME="$FH5" CLAUDE_CONFIG_DIR="$d" bash install.sh "$@" 2>&1)"; rc=$?; }
f=""
for d in "$R5" "$R5/sub" "$CPY" rel; do
    cc "$d"; [[ $rc -ne 0 && "$o" == "stopped: "* && "$o" != *$'\n'* ]] || f+=" ${d##*/}"
done
cc "$R5" --uninstall; [[ $rc -ne 0 ]] || f+=" uninstall-in-clone"
(cd "$REPO" && HOME="$FH5" bash install.sh --uninstall >/dev/null 2>&1) && f+=" uninstall-from-another-clone"
[[ "$(snap "$FH5")" == "$s5" ]] || f+=" home-or-clone-changed"
[[ "$(snap "$CPY")" == "$sc" && ! -e "$R5/sub" ]] || f+=" copy-changed"
# guards: CLAUDE_CONFIG_DIR naming the clone, a folder in it, a copy of the repo or a relative path,
# where links and the settings removal would move the repo's own hooks/ aside or delete its settings.json (safety);
# or --uninstall run from another clone taking away this one's links and its seeded settings.json (safety)
check "CLAUDE_CONFIG_DIR at the clone, inside it, at a repo copy or relative, or --uninstall from another clone: exit non-zero, nothing changed" "" "$f"
f=""
cc "$ALT" --unistall; [[ $rc -ne 0 && ! -e "$ALT" ]] || f+=" unknown-argument-installed"
cc "$ALT" --uninstall
[[ $rc -ne 0 && "$o" == *"no install of this clone in"* && "$o" == *"~/.claude holds one"* && ! -e "$ALT" ]] || f+=" uninstall-elsewhere"
cc "$ALT"; [[ $rc -eq 0 && -L "$ALT/hooks" && "$ALT/hooks" -ef "$R5/hooks" && -f "$ALT/settings.json" && "$(rules_in "$ALT")" == "again.md dang.md shared.md x.md " ]] || f+=" install"
# A seed from before the marker existed: a re-run marks it while it is still a fresh seed, first
# with a directory in the marker's place, which no write gets past.
rm -f "$ALT/settings.json.seeded"; mkdir "$ALT/settings.json.seeded"; cc "$ALT"
[[ $rc -ne 0 && "$o" == *"could not write $ALT/settings.json.seeded, the mark of "* ]] || f+=" mark-failure-unreported"
rmdir "$ALT/settings.json.seeded"; cc "$ALT"; [[ -s "$ALT/settings.json.seeded" ]] || f+=" old-seed-not-marked"
echo '{"zzProbe":1}' > "$ALT/setup-settings.json"
cc "$ALT" --settings; [[ $rc -eq 0 && "$(js "$ALT/settings.json" 'd.get("zzProbe")')" == 1 && -z "$(cd "$ALT" && ls -d settings.json.pre-* 2>/dev/null)" ]] || f+=" settings"
cc "$ALT" --uninstall; [[ $rc -eq 0 && ! -L "$ALT/hooks" && ! -e "$ALT/skills" && ! -e "$ALT/settings.json" && -f "$R5/skills/synced/app-skill/SKILL.md" && -d "$ALT/rules" && -z "$(rules_in "$ALT")" ]] || f+=" uninstall"
link "$R5/private/rules/shared.md" "$ALT/rules/shared.md"
cc "$ALT" --uninstall; [[ $rc -eq 0 && -z "$(rules_in "$ALT")" ]] || f+=" uninstall-of-rules-alone"
[[ "$(snap "$FH5/.claude")" == "$s5h" ]] || f+=" home-.claude-changed"
# guards: install, --settings or --uninstall under CLAUDE_CONFIG_DIR writing to or removing from
# ~/.claude, or an uninstall there finding nothing and reporting success, or finding only rules
# links and leaving them (safety; contract: the /setup install: line, skills/setup/state.sh), or a
# seed made before settings.json.seeded existed stays unmarked, so --settings keeps it as the
# .pre-global uninstall puts back (safety; the re-run that marks it is its own run), or a mark that
# cannot be written passes in silence with exit 0, the same hole (safety), or an argument
# install.sh does not know, a mistyped --uninstall, runs a full install (safety)
check "CLAUDE_CONFIG_DIR elsewhere: install, --settings and --uninstall work there only; an uninstall that finds nothing says so" "" "$f"

mkdir -p "$T/oldbash"; sed 's/"${BASH_VERSINFO:-0}"/3/' "$ROOT_DIR/install.sh" > "$T/oldbash/install.sh"
o="$(HOME="$T/oldhome" bash "$T/oldbash/install.sh" 2>&1)"; orc=$?
# guards: install.sh run by an older bash (macOS ships 3.2) half-linking ~/.claude before a bash 4
# feature fails (safety); old bash is faked by putting 3 in place of BASH_VERSINFO in a copy
check "old bash: one line, exit 1, nothing made" "1|1|1|absent" \
    "$(grep -c . <<<"$o")|$(has '^install.sh needs bash 4 or newer; this is bash ' "$o")|$orc|$([[ -e "$T/oldhome" ]] && echo made || echo absent)"
summary
