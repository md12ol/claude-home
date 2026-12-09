#!/usr/bin/env bash
# Bootstrap this clone into the config dir, ${CLAUDE_CONFIG_DIR:-$HOME/.claude} (written ~/.claude
# below), or re-run after a pull. Idempotent, reversible.
#
#     bash <clone>/install.sh                         link CLAUDE.md, hooks/, skills/ into ~/.claude
#                                           (agents/ too where the clone has one)
#                                           and each private/rules/*.md into ~/.claude/rules/,
#                                           seed settings.json when there is none, set core.hooksPath
#     bash <clone>/install.sh --settings              also merge the repo's settings into ~/.claude/settings.json,
#                                           keeping the old file as .pre-global, or .pre-merge for a changed seed
#     bash <clone>/install.sh --uninstall             remove the links and put back whatever was there before;
#                                           remove the settings.json install seeded (settings.json.seeded;
#                                           an edited one is kept as .pre-uninstall), restore any .pre-global
#                                           (a live settings.json changed since is kept as .pre-uninstall);
#                                           a .pre-merge and rules/ files of your own stay, named
#
# ~/.claude stays the app's folder (sessions, caches, credentials). The repo stays readable on its own.
# settings.json is written, not linked: Claude Code rewrites that file itself, and an atomic write would
# replace a link with a plain file. It is composed by hooks/settings_merge.py (Python 3): the live file
# with settings.json, private/settings.json and ~/.claude/setup-settings.json laid over it, each where
# it exists. skills/synced/ is app-managed; it moves into the repo (ignored).

# The hooks and skills use bash 4 features (mapfile, associative arrays), so an older bash, such as
# the one macOS ships, stops here before anything is touched; written so that bash 3 parses it.
[ "${BASH_VERSINFO:-0}" -ge 4 ] 2>/dev/null || { echo "install.sh needs bash 4 or newer; this is bash ${BASH_VERSION:-unknown}" >&2; exit 1; }
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$here" || exit 1
# shellcheck source=hooks/lib.sh
. hooks/lib.sh
# shellcheck disable=SC2088
dot="${CLAUDE_CONFIG_DIR:-$HOME/.claude}" sd="~/.claude" via=""
if [[ "$dot" != "$HOME/.claude" && ! "$dot" -ef "$HOME/.claude" ]]; then sd="$dot" via=" (CLAUDE_CONFIG_DIR)"; fi

phys_path() {        # phys_path <path>: its physical path, through its nearest existing ancestor
    local p="${1//\\//}" rest="" b
    while [[ ! -d "$p" && "$p" == */* ]]; do rest="/${p##*/}$rest"; p="${p%/*}"; done
    b="$(cd -P "${p:-/}" 2>/dev/null && pwd -P)" || return 1
    printf '%s%s\n' "${b%/}" "$rest"
}

# A relative CLAUDE_CONFIG_DIR names a different folder from every working directory; linking a
# clone into itself, or into a copy of the repo, would move its own hooks/ and skills/ aside.
stop() { echo "stopped: $*; nothing changed" >&2; exit 1; }
[[ "$dot" == /* || "$dot" =~ ^[A-Za-z]:[\\/] ]] || stop "CLAUDE_CONFIG_DIR is not an absolute path ($dot); set it to the full path of the folder Claude Code uses"
pdot="$(phys_path "$dot")" || pdot="$dot"
if [[ "$dot" -ef "$here" || "$pdot/" == "$(pwd -P)/"* ]]; then
    stop "the config dir $sd$via is this clone or a folder inside it; point it at the folder Claude Code keeps its settings in"
fi
[[ ! -f "$dot/install.sh" || ! -f "$dot/project.conf.example" ]] || stop "the config dir $sd$via holds a copy of this repo (install.sh, project.conf.example); a clone is linked into Claude Code's own folder, never into another clone"
case "${1:-}" in
    ""|--settings|--uninstall) [[ $# -le 1 ]] || stop "one argument at most, --settings or --uninstall" ;;
    *) stop "unknown argument '$1' (use --settings, --uninstall, or none)" ;;
esac
LINKED="CLAUDE.md hooks skills agents"
aside_suffix=".pre-global"
PY="$(find_python)" || PY=""
layers=(settings.json private/settings.json "$dot/setup-settings.json")
seeded="$dot/settings.json.seeded"

# compose <base> <out>: writes to <out> the settings.json install places over <base> (a missing
# file, or "", for a seed) and prints the top-level keys that differ from <base>, empty when none.
compose() {
    local keys
    [[ -n "$PY" ]] || return 1
    keys="$("$PY" hooks/settings_merge.py "$1" "$2" "${layers[@]}")" || return 1
    printf '%s\n' "${keys//$'\r'/}"
}

# installed_from <base>: the live settings.json is byte for byte what install composes over <base>,
# so removing it loses nothing. False when it cannot be checked.
installed_from() {
    local composed="$dot/settings.json.new" r=1
    compose "$1" "$composed" >/dev/null 2>&1 && cmp -s "$composed" "$dot/settings.json" && r=0
    rm -f "$composed"
    return "$r"
}

# settings.json.seeded marks a settings.json install seeded, holding the cksum of what install last
# wrote there. mark_seed records it, an empty line where cksum fails; seed_unchanged is true while
# the live file still matches, so a checksum that could not be taken or read counts as a change.
mark_seed() {
    local s
    s="$(cksum < "$dot/settings.json" 2>/dev/null)" || s=""
    printf '%s\n' "$s" 2>/dev/null > "$seeded" && return 0
    echo "could not write $sd/settings.json.seeded, the mark of a settings.json install seeded: without it, --settings keeps the seed as the .pre-global uninstall puts back" >&2
    return 1
}
seed_unchanged() {
    local s m=""
    s="$(cksum < "$dot/settings.json" 2>/dev/null)" && [[ -n "$s" ]] || return 1
    IFS= read -r m < "$seeded" 2>/dev/null
    [[ "$s" == "${m%$'\r'}" ]]
}

free_path() {        # free_path <path>: <path> when nothing is there, else the first free <path>.<n>
    local p="$1" n=1
    [[ -e "$p" || -L "$p" ]] || { printf '%s\n' "$p"; return; }
    while [[ -e "$p.$n" || -L "$p.$n" ]]; do n=$((n + 1)); done
    printf '%s\n' "$p.$n"
}

note_numbered() {    # note_numbered <path>: name each <path>.<n> that uninstall does not restore
    local c
    for c in "$1".[0-9]*; do
        [[ -e "$c" ]] && echo "left ${c/#$HOME/\~} in place (a later copy); merge it by hand if you need it"
    done
    return 0
}

# link_into_dot <name>: ~/.claude/<name> -> <repo>/<name>, moving the user's own aside. Returns 1 when
# the link cannot be made, with the old entry (and skills/synced) put back where they were.
link_into_dot() {
    local name="$1" phys want aside="" synced_moved=""
    local target="$here/$name" linkpath="$dot/$name"
    [[ -e "$target" ]] || { echo "skip $name (not in the repo)"; return 0; }
    want="$(cd "$target" 2>/dev/null && pwd -P || readlink -f "$target")"
    if [[ -L "$linkpath" ]]; then
        phys="$(cd "$linkpath" 2>/dev/null && pwd -P || readlink -f "$linkpath" 2>/dev/null)"
        if [[ "$phys" == "$want" ]]; then echo "linked $name"; return 0; fi
        # A link that leads nowhere, or into another clone of this repo, is an install's own and is
        # replaced; any other is the user's and is moved aside below.
        if [[ ! -e "$linkpath" ]]; then
            rm -f "$linkpath"
        elif _is_config_repo "${phys%/*}"; then
            rm -f "$linkpath" && echo "relinked $name (was $phys)"
        fi
    elif [[ "$name" == "skills" && -d "$linkpath/synced" && ! -e "$target/synced" ]]; then
        mv "$linkpath/synced" "$target/synced" && synced_moved=1 && echo "moved skills/synced into the repo (ignored there)"
    fi
    if [[ -e "$linkpath" ]]; then
        aside="$(free_path "$linkpath$aside_suffix")"
        if mv "$linkpath" "$aside"; then
            echo "moved the old $sd/$name aside as ${aside##*/}"
        else
            aside=""
        fi
        if [[ -n "$aside" && "$name" == skills ]]; then
            local own="" d adopt=""
            for d in "$aside"/*/; do
                [[ -f "${d}SKILL.md" ]] && { d="${d%/}"; own+="${own:+, }${d##*/}"; }
            done
            [[ ! -d "$here/skills/add-skill" ]] || adopt="; type /add-skill to adopt one into the shared repo"
            [[ -z "$own" ]] || echo "parked your own skills in $sd/${aside##*/}: $own (Claude no longer sees them$adopt)"
        fi
    fi
    # ln -s onto an entry that is still there would put the link inside it.
    if [[ ! -e "$linkpath" ]]; then
        if is_windows; then
            MSYS=winsymlinks:nativestrict ln -s "$target" "$linkpath"
        else
            ln -s "$target" "$linkpath"
        fi
    fi
    if [[ -L "$linkpath" && "$linkpath" -ef "$target" ]]; then echo "linked $name"; return 0; fi
    echo "FAILED to link $name" >&2
    if [[ -n "$aside" && ! -e "$linkpath" ]] && mv "$aside" "$linkpath"; then
        echo "put the old $sd/$name back" >&2
    fi
    if [[ -n "$synced_moved" && -d "$linkpath" && ! -e "$linkpath/synced" ]] && mv "$target/synced" "$linkpath/synced"; then
        echo "moved skills/synced back" >&2
    fi
    return 1
}

unlink_from_dot() {  # unlink_from_dot <name>: remove the clone's link and put the .pre-global entry back
    local name="$1" e
    local linkpath="$dot/$name"
    # A live link that leads elsewhere is the user's own and stays.
    [[ -L "$linkpath" && ( ! -e "$linkpath" || "$linkpath" -ef "$here/$name" ) ]] && rm -f "$linkpath" && echo "unlinked $name"
    # A link of the user's own goes back first, so that skills/synced returns into the folder it leads to.
    if [[ -L "$linkpath$aside_suffix" && -e "$linkpath$aside_suffix" && ! -e "$linkpath" && ! -L "$linkpath" ]]; then
        mv "$linkpath$aside_suffix" "$linkpath" && echo "restored $sd/$name"
    fi
    # skills/synced came from whichever config dir was linked first; ~/.claude still using it keeps it.
    if [[ "$name" == "skills" && -n "$via" && -d "$here/skills/synced" && -L "$HOME/.claude/skills" && "$HOME/.claude/skills" -ef "$here/skills" ]]; then
        echo "left skills/synced in the repo: ~/.claude still links skills to it"
    elif [[ "$name" == "skills" && -d "$here/skills/synced" && ! -e "$linkpath/synced" ]]; then
        mkdir -p "$linkpath" && mv "$here/skills/synced" "$linkpath/synced" && echo "moved skills/synced back"
    fi
    if [[ -e "$linkpath$aside_suffix" || -L "$linkpath$aside_suffix" ]]; then
        if [[ -e "$linkpath" ]]; then
            if [[ "$name" == "skills" && ! -L "$linkpath$aside_suffix" ]]; then
                # only synced was put back; the rest of the old folder moves in, and a name both hold stays aside
                for e in "$linkpath$aside_suffix"/* "$linkpath$aside_suffix"/.[!.]* "$linkpath$aside_suffix"/..?*; do
                    [[ -e "$e" || -L "$e" ]] || continue
                    [[ -e "$linkpath/${e##*/}" || -L "$linkpath/${e##*/}" ]] || mv "$e" "$linkpath/"
                done
                if rmdir "$linkpath$aside_suffix" 2>/dev/null; then
                    echo "restored $sd/$name"
                else
                    echo "both $sd/$name and $name$aside_suffix hold the same names; merge by hand" >&2
                fi
            else
                echo "both $sd/$name and $name$aside_suffix exist; merge by hand" >&2
            fi
        else
            mv "$linkpath$aside_suffix" "$linkpath" && echo "restored $sd/$name"
        fi
    fi
    note_numbered "$linkpath$aside_suffix"
}

# own_rule <path>: <path> is a link install made. Its text is <a clone>/private/rules/<the link's
# own name>, and that clone is this one, or the link leads nowhere: the clone has moved since, or the
# rule left it. A live link into another clone's private/rules/ is that clone's, and a link under
# another name is the user's.
own_rule() {
    local t
    [[ -L "$1" ]] && t="$(readlink "$1" 2>/dev/null)" || return 1
    t="${t//\\//}"
    [[ "$t" == /* || "$t" == [A-Za-z]:/* ]] || return 1
    [[ "$t" == */private/rules/"${1##*/}" ]] || return 1
    [[ ! -e "$1" || "${t%/private/rules/*}" -ef "$here" ]]
}

# Windows makes a native symlink only with Developer Mode on or from an elevated shell, and its
# refusal names neither.
link_hint() { is_windows && echo " (on Windows, symlinks need Developer Mode on, or Git Bash run as administrator)"; }
# link_rules: ~/.claude/rules/<name>.md -> <repo>/private/rules/<name>.md, one link per file; a
# link whose file has left private/rules/ is removed. ~/.claude/rules/ is the machine's own folder:
# a file or a link of the user's already there under the same name stays and the clone's is not
# linked, since moving it aside would take a rule written for this machine out of every session.
# Returns 1 when a link cannot be made.
link_rules() {
    local src="$here/private/rules" dst="$dot/rules" f l name r=0
    for l in "$dst"/*.md; do
        own_rule "$l" && [[ ! -e "$l" && ! -f "$src/${l##*/}" ]] && rm -f "$l" && echo "unlinked rules/${l##*/} (no longer in private/rules/)"
    done
    for f in "$src"/*.md; do
        [[ -f "$f" ]] || continue
        name="${f##*/}"; l="$dst/$name"
        own_rule "$l" && [[ ! -e "$l" ]] && rm -f "$l"    # the link a moved clone left: made again below
        if [[ "$l" -ef "$f" ]]; then echo "linked rules/$name"; continue; fi
        if [[ -e "$l" || -L "$l" ]]; then
            echo "kept $sd/rules/$name, this machine's own; private/rules/$name is not linked (rename one of them to load both)"
            continue
        fi
        mkdir -p "$dst" && link "$f" "$l"
        if [[ -L "$l" ]]; then echo "linked rules/$name"; else echo "FAILED to link rules/$name$(link_hint)" >&2; r=1; fi
    done
    return "$r"
}

unlink_rules() {     # unlink_rules: remove the links link_rules made; all else in rules/ stays, named
    local l left=""
    for l in "$dot/rules"/*.md; do
        own_rule "$l" && rm -f "$l" && echo "unlinked rules/${l##*/}" && continue
        [[ -e "$l" ]] && left+="${left:+, }${l##*/}"
    done
    [[ -z "$left" ]] || echo "left in $sd/rules/, which Claude Code still loads: $left (your own, or written by a skill)"
    return 0
}

# restore_settings: put settings.json.pre-global back, first copying a live file that is not what
# install composed over it to the first free settings.json.pre-uninstall[.<n>]. Returns 1, changing
# nothing, when that copy fails.
restore_settings() {
    local live="$dot/settings.json" kept
    if [[ -f "$live" ]] && ! installed_from "$live.pre-global"; then
        kept="$(free_path "$live.pre-uninstall")"
        if ! cp "$live" "$kept"; then
            echo "could not copy $sd/settings.json aside; it and settings.json.pre-global are left as they are" >&2
            return 1
        fi
        echo "kept the live $sd/settings.json as ${kept##*/}: it is not what install wrote (changed since, or not checked without Python 3)"
    fi
    mv -f "$live.pre-global" "$live" && echo "restored settings.json"
}

installed_in() {     # installed_in <dir>: <dir> holds a link to this clone or a copy install set aside
    local n
    for n in $LINKED; do
        [[ -L "$1/$n" && "$1/$n" -ef "$here/$n" ]] && return 0
        [[ -e "$1/$n$aside_suffix" || -L "$1/$n$aside_suffix" ]] && return 0
    done
    for n in "$1/rules"/*.md; do own_rule "$n" && return 0; done
    [[ -e "$1/settings.json$aside_suffix" ]]
}

[[ -z "$via" ]] || echo "config dir: $dot$via"
if [[ "${1:-}" == "--uninstall" ]]; then
    # An install made with CLAUDE_CONFIG_DIR unset lives in ~/.claude, which this run never touches.
    if [[ -n "$via" ]] && ! installed_in "$dot"; then
        echo "no install of this clone in $dot (no link to it, no .pre-global copy); nothing changed" >&2
        if installed_in "$HOME/.claude"; then
            echo "~/.claude holds one: run --uninstall with CLAUDE_CONFIG_DIR unset to remove it" >&2
        fi
        exit 1
    fi
    # Another clone's install owns the settings.json and the .pre-global entries beside its links.
    for n in $LINKED; do
        l="$dot/$n"
        [[ -L "$l" && -e "$l" && ! "$l" -ef "$here/$n" ]] || continue
        phys="$(cd "$l" 2>/dev/null && pwd -P || readlink -f "$l" 2>/dev/null)"
        ! _is_config_repo "${phys%/*}" || stop "$sd/$n links into another clone, ${phys%/*}: run that clone's install.sh --uninstall"
    done
    for n in $LINKED; do unlink_from_dot "$n"; done
    unlink_rules
    status=0
    kept=""
    if [[ -f "$dot/settings.json.pre-global" ]]; then
        restore_settings || { status=1; kept=1; }
    elif [[ -f "$dot/settings.json" ]]; then
        if [[ -f "$seeded" ]]; then
            # The marker proves there was no settings.json before install, so a seed edited since goes too.
            if ! seed_unchanged; then
                aside="$(free_path "$dot/settings.json.pre-uninstall")"
                if cp "$dot/settings.json" "$aside"; then
                    echo "kept the live $sd/settings.json as ${aside##*/}: install seeded it, and it was changed since"
                else
                    echo "could not copy $sd/settings.json aside; it is left as it is" >&2
                    status=1 kept=1
                fi
            fi
        elif ! installed_from ""; then
            kept=1
            echo "kept $sd/settings.json: it is not the file install seeded (edited after install, or not checked without Python 3)"
        fi
        if [[ -z "$kept" ]]; then
            if ! rm -f "$dot/settings.json"; then
                echo "could not remove $sd/settings.json" >&2
                status=1 kept=1
            else
                echo "removed $sd/settings.json"
            fi
        fi
    fi
    # A settings.json left in place keeps its marker.
    [[ -n "$kept" ]] || rm -f "$seeded" || status=1
    note_numbered "$dot/settings.json.pre-global"
    for c in "$dot/settings.json.pre-merge" "$dot/settings.json.pre-merge".[0-9]*; do
        [[ -e "$c" ]] && echo "left $sd/${c##*/} in place: the seed as it was before a --settings merge, which uninstall does not put back; merge it by hand if you need it"
    done
    rm -f "$dot/.hook_python" || status=1    # the guard hook's interpreter cache, written on its first run
    echo "uninstalled; the repo at $here is untouched"
    exit "$status"
fi

mkdir -p "$dot"
# Without a .git of its own here, git would set the key in whichever repository encloses the folder.
if [[ -e .git ]]; then
    git config core.hooksPath githooks && echo "core.hooksPath=githooks"
else
    echo "core.hooksPath not set: $here is not a git checkout of its own, so the pre-commit checks are off" >&2
fi
for f in settings.json private/settings.json; do
    # The count, not grep -q: under pipefail its early exit makes git's SIGPIPE a failure.
    if [[ "$(git show ":$f" 2>/dev/null | grep -cE '"(allow|additionalDirectories)"[[:space:]]*:')" != 0 ]]; then
        echo "$f in the index carries machine-specific keys; pre-commit will refuse it" >&2
    fi
done

link_failed=""
for n in $LINKED; do link_into_dot "$n" || link_failed+=" $n"; done
# The repo's settings.json runs the hooks through ~/.claude/hooks, so it is not written over a
# missing link.
if [[ -n "$link_failed" ]]; then
    echo "stopped: could not link$link_failed; settings.json is left as it was$(link_hint)" >&2
    exit 1
fi
rules_status=0
link_rules || rules_status=1

# settings.json: seeded when ~/.claude has none. An existing one is the machine's (it carries
# permissions and whatever Claude Code wrote itself), so the repo's settings are only merged into
# it on `--settings`, with the previous file kept as settings.json.pre-global, or the first free
# .pre-global.<n> when an earlier run's copy is already there. A seed (settings.json.seeded) never
# becomes a .pre-global: uninstall would put it back, with hooks that uninstall takes away. One
# changed since install wrote it is copied to settings.json.pre-merge[.<n>] instead, since the merge
# replaces a top-level key whole. A seed made before the marker existed is marked while it is still
# byte for byte a fresh seed.
live="$dot/settings.json" new="$dot/settings.json.new" settings_status=0
place_settings() {   # place_settings: move the composed file over the live one; on failure remove it and return 1
    mv -f "$new" "$live" && return 0
    rm -f "$new"
    echo "could not write $sd/settings.json: the move into place failed" >&2
    return 1
}
if [[ -f "$live" && ! -f "$seeded" && ! -f "$live.pre-global" ]] && installed_from ""; then mark_seed || settings_status=1; fi
if [[ -z "$PY" ]]; then
    if [[ ! -f "$live" ]]; then
        echo "no $sd/settings.json seeded: no Python 3 found to compose it (install Python 3 and re-run)" >&2
        settings_status=1
    elif [[ "${1:-}" == "--settings" ]]; then
        echo "$sd/settings.json left alone: no Python 3 found to merge the repo's settings into it" >&2
        settings_status=1
    else
        echo "settings.json not compared with $sd/settings.json: no Python 3 found; left alone"
    fi
elif ! keys="$(compose "$live" "$new")"; then
    rm -f "$new"
    echo "$sd/settings.json left alone: the settings could not be composed" >&2
    settings_status=1
elif [[ ! -f "$live" ]]; then
    if place_settings; then echo "seeded $sd/settings.json"; mark_seed || settings_status=1; else settings_status=1; fi
elif [[ -z "$keys" ]]; then
    rm -f "$new"
    echo "settings.json unchanged"
elif [[ "${1:-}" == "--settings" && -f "$seeded" ]]; then
    copy="no copy is kept"
    if ! seed_unchanged; then
        prev="$(free_path "$live.pre-merge")"
        if ! cp "$live" "$prev"; then
            rm -f "$new"
            echo "could not keep a copy of $sd/settings.json; left it alone" >&2
            exit 1
        fi
        copy="previous kept as ${prev##*/}, which uninstall does not put back: it changed since, or cksum could not check it"
    fi
    if place_settings; then
        echo "merged the repo's settings into $sd/settings.json: $keys (install seeded it; $copy)"
        mark_seed || settings_status=1
    else
        settings_status=1
    fi
elif [[ "${1:-}" == "--settings" ]]; then
    prev="$(free_path "$live.pre-global")"
    if ! cp "$live" "$prev"; then
        rm -f "$new"
        echo "could not keep a copy of $sd/settings.json; left it alone" >&2
        exit 1
    fi
    if place_settings; then
        echo "merged the repo's settings into $sd/settings.json: $keys (previous kept as ${prev##*/})"
    else
        rm -f "$prev"
        settings_status=1
    fi
else
    rm -f "$new"
    echo "the repo's settings differ from $sd/settings.json in $keys; left alone (re-run with --settings to merge them in, or copy the live change into the repo)"
fi
# The hook commands name ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks, so a session pointed at a copy of
# this repo runs the copy's hooks; a live file from before runs ~/.claude's whatever the session's dir.
if grep -q '"bash \\"\$HOME/\.claude/hooks/' "$dot/settings.json" 2>/dev/null; then
    echo "$sd/settings.json runs the hooks from \$HOME/.claude/hooks; the repo's copy runs them from \${CLAUDE_CONFIG_DIR:-\$HOME/.claude}/hooks (copy those hook commands in, or re-run with --settings)"
fi

chmod +x hooks/*.sh githooks/* install.sh 2>/dev/null || true
echo "done"
exit "$((settings_status | rules_status))"
