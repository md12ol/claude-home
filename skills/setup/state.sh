#!/usr/bin/env bash
# Prints what /setup has set up on this machine, read from the files it writes, so a rerun
# starts from the truth. Reads nothing else of the config dir; never settings.json.
#
#     bash state.sh
#
# Prints, one per line:
#   config dir: <dir>                       ${CLAUDE_CONFIG_DIR:-$HOME/.claude}
#   desk: <folder> (in <rules file>)        or `desk: <folder> (in <rules file>; no such folder)`,
#                                           or `desk: none (no desk: line in <rules file>)`
#   RD_DESK: <folder> (wins over the desk: line)    only when RD_DESK is set
#   desk fetch: direct|landing|neither line /setup writes (in <desk>/rules.md)
#                                           only when that desk's rules.md exists
#   email style: <file> (found|missing)
#                                           the desk lines only where the config dir's
#                                           skills/research-desk/ exists, the email style line only
#                                           where the config dir's skills/email-draft/ exists
#   automatic updates: on (<marker>) | off (no <marker>)
#   setup settings: <file> (missing) | <file>, then one `  <key>=<JSON value>` line per key held
#   private folder: none (no <clone>/private) | <clone>/private (holds: <parts>; missing: <parts>),
#                   the parts being settings.json traps.md test-notes.md rules/, `none` for an empty list
#   worktree root: beside each checkout, ../<project>-worktrees (no <file>) | <folder> (in <file>),
#                  with `; no such folder` inside the brackets where the folder is missing; a
#                  first line the hooks do not take as a root prints the `beside each checkout`
#                  form with `(not used: the first line of <file>, '<line>', is not an absolute
#                  or ~/ path)`
#   install: bash "<clone>/install.sh" --settings, with CLAUDE_CONFIG_DIR="<dir>" in front when the
#            config dir is not $HOME/.claude
# Exit 0; a setup-settings.json that cannot be read prints its `NOT WRITTEN: ...` reason as
# `  unreadable: ...` under its line.
set -uo pipefail
env_soft=1 env_locate=1 . "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../hooks/lib.sh
. "$here/../../hooks/lib.sh"
clone="$(cd -P "$here/../.." && pwd -P)"
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
echo "config dir: $(tool_path "$cfg")"

if [[ -d "$here/../research-desk" ]]; then
    rules="$cfg/rules/research-desk.md"
    d="$(sed -n 's/^desk: *//p' "$rules" 2>/dev/null | head -n 1 | tr -d '\r')"
    if [[ -z "$d" ]]; then echo "desk: none (no desk: line in $(tool_path "$rules"))"
    else
        # No pattern substitution: its replacement would read an & in the home folder's name as the match.
        x="$d"; [[ "$x" != '~/'* ]] || x="$HOME/${x#\~/}"
        miss=""; [[ -d "$x" ]] || miss="; no such folder"
        echo "desk: $d (in $(tool_path "$rules")$miss)"
    fi
    [[ -z "${RD_DESK:-}" ]] || echo "RD_DESK: $RD_DESK (wins over the desk: line)"
    dk="${RD_DESK:-$d}"; [[ "$dk" != '~/'* ]] || dk="$HOME/${dk#\~/}"
    if [[ -n "$dk" && -f "$dk/rules.md" ]]; then
        f="$(awk '/<!--/ { c = 1 }
            !c && /^- The desk opens pages direct to the PDF/ { print "direct"; exit }
            !c && /^- The desk opens landing pages only/ { print "landing"; exit }
            /-->/ { c = 0 }' "$dk/rules.md")"
        echo "desk fetch: ${f:-neither line /setup writes} (in $(tool_path "$dk/rules.md"))"
    fi
fi

if [[ -d "$here/../email-draft" ]]; then
    st="$cfg/email-style.md"
    if [[ -f "$st" ]]; then echo "email style: $(tool_path "$st") (found)"; else echo "email style: $(tool_path "$st") (missing)"; fi
fi

mk="$cfg/auto-update"
if [[ -e "$mk" ]]; then echo "automatic updates: on ($(tool_path "$mk"))"
else echo "automatic updates: off (no $(tool_path "$mk"))"; fi

ss="$cfg/setup-settings.json"
if [[ ! -f "$ss" ]]; then echo "setup settings: $(tool_path "$ss") (missing)"
else
    echo "setup settings: $(tool_path "$ss")"
    if PY="$(find_python)"; then
        "$PY" "$here/settings.py" show "$ss" | tr -d '\r' | sed -e 's/^NOT WRITTEN: /unreadable: /' -e 's/^/  /'
    else
        echo "  (no Python 3 to read it; the file as it is:)"; sed 's/^/  /' "$ss"
    fi
fi

pd="$clone/private"
if [[ ! -d "$pd" ]]; then echo "private folder: none (no $(tool_path "$pd"))"
else
    holds="" missing=""
    for p in settings.json traps.md test-notes.md rules/; do
        if [[ -e "$pd/$p" ]]; then holds+=" $p"; else missing+=" $p"; fi
    done
    echo "private folder: $(tool_path "$pd") (holds:${holds:- none}; missing:${missing:- none})"
fi

wf="$cfg/worktrees-root"
worktrees_machine_root
if [[ ! -f "$wf" ]]; then echo "worktree root: beside each checkout, ../<project>-worktrees (no $(tool_path "$wf"))"
elif [[ -z "$_WR" ]]; then
    echo "worktree root: beside each checkout, ../<project>-worktrees (not used: the first line of $(tool_path "$wf"), '$_WR_LINE', is not an absolute or ~/ path)"
else
    miss=""; [[ -d "$_WR" ]] || miss="; no such folder"
    echo "worktree root: $_WR_LINE (in $(tool_path "$wf")$miss)"
fi

# The user runs the command in a plain bash (Git Bash on Windows), where CLAUDE_CONFIG_DIR may not be set.
pre=""
[[ "$cfg" == "$HOME/.claude" || "$cfg" -ef "$HOME/.claude" ]] || pre="CLAUDE_CONFIG_DIR=\"$cfg\" "
echo "install: ${pre}bash \"$clone/install.sh\" --settings"
exit 0
