#!/usr/bin/env bash
# Prints /setup's question panels ready to pass to AskUserQuestion, each question carrying the
# current value that state.sh reports as `now: ...`.
#
#     bash panels.sh what [desk|style|updates|settings|private|worktrees ...]    none named: all six
#     bash panels.sh values [desk-existing|desk-new|fetch|style|style-file ...]
#     bash panels.sh push
#     bash panels.sh settings all|<group>...
#
# The desk names (desk, desk-existing, desk-new, fetch, push) exist only where the config dir's
# skills/research-desk/ exists, and the email style names (style, style-file) only where the config
# dir's skills/email-draft/ exists: without that folder none of them is asked or accepted.
#
# The groups are attribution, permission, model, notifications, housekeeping, appearance, remote.
# `style` is three questions (tone, greeting, sign-off). `desk-existing` and `style-file` offer what
# they find under the home folder, three levels deep: folders holding catalogue/ and rules.md, and
# .md files with email and style in their name. With none found, the first offers a new desk and the
# second a style written from answers, in place of a list.
#
# Prints, per panel of at most four questions, the questions in the order of the lists above
# whatever the order of the names:
#   panel <i> of <n>: <mode> (<the name or settings key of each question>)
#   {"questions": [ ... ]}       one question per line, each with question, header (12 characters
#                                at most), multiSelect false and two to four options of label and
#                                description, the first option `Leave as it is (Recommended)`
#   an empty line
# With nothing to ask: `no panel: nothing to ask`. Exit 0; an unknown mode, name or group prints
# `NOT A PANEL: <why>` alone and exits 1.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
no() { echo "NOT A PANEL: $*"; exit 1; }
mode="${1:-}"; [[ $# -eq 0 ]] || shift
names=" $* "
known() {  # known <allowed names>: every argument is one of them
    local a
    for a in $names; do [[ " $1 " == *" $a "* ]] || no "'$a' is not one of: $1"; done
}
desk_on="" style_on=""
[[ ! -d "$here/../research-desk" ]] || desk_on=1
[[ ! -d "$here/../email-draft" ]] || style_on=1
whats="${desk_on:+desk }${style_on:+style }updates settings private worktrees"
case "$mode" in
    what) known "$whats"; [[ $# -gt 0 ]] || names=" $whats " ;;
    values) known "${desk_on:+desk-existing desk-new fetch }${style_on:+style style-file}" ;;
    push) [[ -n "$desk_on" ]] || no "push needs the config dir's skills/research-desk/"; known "" ;;
    settings)
        known "all attribution permission model notifications housekeeping appearance remote"
        [[ $# -gt 0 ]] || no "settings needs all or a group: attribution permission model notifications housekeeping appearance remote"
        [[ "$names" != *" all "* ]] || names=" attribution permission model notifications housekeeping appearance remote " ;;
    *) no "usage: panels.sh what|values|push|settings [names]" ;;
esac
want() { [[ "$names" == *" $1 "* ]]; }

# --- the current values, from state.sh's lines
desk="none" desk_dir="" fetch="" style_file="" style="missing" updates="off" private="none" wt="" wt_unused=""
declare -A chosen=()
keys=()
cap() { _c="$1"; ((${#_c} <= 60)) || _c="${_c:0:60}..."; }   # cap <value>: sets _c to it, cut to 60 characters
# Read through a here-string: under Git Bash a `< <(...)` can read another process's data.
state="$(bash "$here/state.sh" 2>/dev/null)"
while IFS= read -r l; do
    l="${l%$'\r'}"
    case "$l" in
        'desk: none ('*) ;;
        'desk: '*) desk="${l#desk: }"; desk="${desk% (in *}"; desk_dir="$desk" ;;
        'RD_DESK: '*) desk_dir="${l#RD_DESK: }"; desk_dir="${desk_dir% (wins over *}"; desk="$desk_dir (RD_DESK)" ;;
        'desk fetch: '*) fetch="${l#desk fetch: }"; fetch="${fetch%% *}" ;;
        'email style: '*) style_file="${l#email style: }"; style="${style_file##* (}"; style="${style%)}"; style_file="${style_file% (*}" ;;
        'automatic updates: on '*) updates="on" ;;
        'private folder: none ('*) ;;
        'private folder: '*) private="${l#private folder: }" ;;
        'worktree root: beside each checkout'*'(not used: '*) wt_unused=1 ;;
        'worktree root: beside each checkout'*) ;;
        'worktree root: '*) wt="${l#worktree root: }"; wt="${wt% (in *}" ;;
        '  '*=*) l="${l#  }"; [[ ! "${l%%=*}" =~ ^[A-Za-z_][A-Za-z0-9_.]*$ ]] || { cap "${l#*=}"; keys+=("${l%%=*}"); chosen["${l%%=*}"]="$_c"; } ;;
    esac
done <<<"$state"
[[ "$desk_dir" != '~/'* ]] || desk_dir="$HOME/${desk_dir#\~/}"

# --- JSON
qs=() tags=() _opts=""
js() {  # js <text>: sets _j to <text> as a JSON string, on one line
    local LC_ALL=C s="$1"
    s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//[$'\001'-$'\037']/ }"
    _j="\"$s\""
}
opt() {  # opt <label> <description>: one more option of the question being built
    local l; js "$1"; l="$_j"; js "$2"
    _opts+="${_opts:+, }{\"label\": $l, \"description\": $_j}"
}
leave() { opt "Leave as it is (Recommended)" "$1"; }
q() {  # q <tag> <header> <question>: closes the question over the options gathered since the last
    local h; js "$2"; h="$_j"; js "$3"
    qs+=("{\"question\": $_j, \"header\": $h, \"multiSelect\": false, \"options\": [$_opts]}"); tags+=("$1"); _opts=""
}
emit() {
    local n=${#qs[@]} i k p=0 total sep
    ((n > 0)) || { echo "no panel: nothing to ask"; return; }
    total=$(((n + 3) / 4))
    for ((i = 0; i < n; i += 4)); do
        p=$((p + 1))
        echo "panel $p of $total: $mode (${tags[*]:i:4})"
        echo '{"questions": ['
        for ((k = i; k < i + 4 && k < n; k++)); do
            sep=","; ((k + 1 < i + 4 && k + 1 < n)) || sep=""
            printf '%s%s\n' "${qs[k]}" "$sep"
        done
        printf ']}\n\n'
    done
}
short() { local p="$1"; [[ "$p" != "$HOME"/* ]] || p="~${p#"$HOME"}"; printf '%s\n' "$p"; }   # a path under the home folder as ~/...

# --- what to set up
if [[ "$mode" == what ]]; then
    if want desk; then
        leave "Nothing about the desk changes."
        opt "Use an existing desk folder" "Names a folder that already holds a desk: its desk: line is written to rules/research-desk.md in the config dir."
        opt "Make a new desk folder" "Makes a new desk (its folders, its rules, a git repo with a first commit) and names it. You add its two allow rules yourself afterwards."
        opt "Stop naming one here" "Removes the desk: line. The desk's folder stays as it is, and the desk skills stop until a desk is named again."
        q desk "Desk" "The Research Desk is the folder where the paper desk keeps its catalogue and requests; /research-desk and research-request stop without one (now: $desk). What should happen with the desk?"
    fi
    if want style; then
        now="no file"; [[ "$style" != found ]] || now="$style_file"
        leave "Nothing about the email style changes."
        opt "Write one from a few answers" "Three more questions (tone, greeting, sign-off), then the file is written. A different previous file is kept beside it as email-style.md.prev."
        opt "Copy a file you have" "One more question asks which file; it is copied into the config dir. A different previous file is kept beside it as email-style.md.prev."
        q style "Email style" "The email style file holds the rules email-draft follows when it drafts an email; without one it writes plainly (now: $now). What should happen with it?"
    fi
    if want updates; then
        leave "Nothing about updates changes."
        opt "Turn on" "Creates the empty file auto-update in the config dir. Each session start then takes the new commits of main without asking."
        opt "Turn off" "Removes that file. The brief says how many commits the clone is behind, and nothing changes until you pull."
        q updates "Updates" "Automatic updates fast-forward the config clone at each session start, so a new release is live without a pull (now: $updates). Which do you want?"
    fi
    if want settings; then
        now="none chosen here"
        if ((${#keys[@]} > 0)); then
            now=""; for k in "${keys[@]}"; do now+="${now:+, }$k=${chosen[$k]}"; done
        fi
        leave "No settings question is asked and no setting changes."
        opt "Go through each group" "Twelve questions in three panels, one per key. Each one can be left as it is."
        q settings "Settings" "Claude Code's own settings (model, permission mode, theme and more) stay as the live settings file has them unless chosen here; the choices are saved as a layer that one command merges in at the end (now: $now). Go through them? To go through only some groups, name them as Other: attribution, permission mode, model and output style, notifications, housekeeping, appearance, remote control."
    fi
    if want private; then
        leave "Nothing in the clone changes."
        opt "Create it" "Makes private/ in the clone with settings.json, traps.md, test-notes.md and rules/, keeping whatever is already there. Your own global traps are then written to private/traps.md instead of traps.local.md in the config dir, whose entries are copied over. Nothing else changes."
        q private "Private dir" "A private/ folder in the clone holds what is yours: a settings layer, your own traps, your rules (which install.sh links into the config dir's rules/) and your test notes. It stays on this machine unless you keep it in a repo of your own, and updates never touch it (now: $private). Keep one in this clone?"
    fi
    if want worktrees; then
        now="beside each checkout, ../<project>-worktrees"; [[ -z "$wt" ]] || now="$wt, one folder per project"
        [[ -z "$wt_unused" ]] || now+="; the saved root is not an absolute or ~/ path, so it is not used"
        moved="Worktrees already made stay where they are and stay listed; new ones go to the new place."
        [[ ! -d "$here/../cleanup-worktrees" ]] || moved="${moved%.}, and /cleanup-worktrees no longer looks under the old root for leftover folders."
        users=()
        for c in sub orchestrate cleanup-worktrees; do [[ ! -d "$here/../$c" ]] || users+=("/$c"); done
        what="the git worktrees of every project that sets no WORKTREES of its own are kept"
        if ((${#users[@]} > 0)); then
            keepers=""
            for ((i = 0; i < ${#users[@]}; i++)); do
                sep=", "; ((i + 1 < ${#users[@]})) || sep=" and "; ((i > 0)) || sep=""
                keepers+="$sep${users[i]}"
            done
            verb="keep"; ((${#users[@]} > 1)) || verb="keeps"
            what="$keepers $verb the git worktrees of every project that sets no WORKTREES of its own"
        fi
        leave "Nothing about the worktree root changes."
        opt "Beside each checkout" "Each project's worktrees go in ../<project>-worktrees, next to its checkout. Removes the saved root. $moved"
        opt "~/worktrees" "One folder per project under worktrees in your home folder. Saves the root and creates the folder. $moved"
        q worktrees "Worktrees" "The worktree root is where $what (now: $now). Where should they go? Type another folder as Other."
    fi
fi

# --- the values
if [[ "$mode" == values ]]; then
    found=()
    if want desk-existing; then
        desks="$(find "$HOME" -mindepth 1 -maxdepth 3 \( -name '.*' -o -name node_modules -o -name AppData -o -name Library \) -prune -o -type d -name catalogue -print 2>/dev/null)"
        while IFS= read -r d; do
            d="${d%/catalogue}"
            # -ef: the current desk may be spelled another way (C:/..., ~/...) than find prints it.
            [[ -f "$d/rules.md" && ! "$d" -ef "$desk_dir" ]] && found+=("$(short "$d")")
            ((${#found[@]} < 3)) || break
        done <<<"$desks"
        if ((${#found[@]} > 0)); then
            leave "The desk line stays as it is."
            for d in "${found[@]}"; do opt "$d" "Holds a desk (catalogue/ and rules.md). Its desk: line is written."; done
            q desk-existing "Desk folder" "One line in the config dir names the desk folder to every desk skill (now: $desk). Which folder holds your desk? Type another path as Other."
        else
            leave "The desk line stays as it is."
            opt "Make a new desk folder instead" "You are asked where to make it."
            q desk-existing "Desk folder" "One line in the config dir names the desk folder to every desk skill (now: $desk). No other folder holding a desk was found in your home folder. Type the path of your desk as Other, or make a new one?"
        fi
    fi
    if want desk-new; then
        free=()
        for d in "$HOME/research-desk" "$HOME/Documents/research-desk"; do
            [[ -d "${d%/*}" && -z "$(ls -A "$d" 2>/dev/null)" && ! -f "$d" ]] && free+=("$(short "$d")")
        done
        n=2; while ((${#free[@]} == 0)); do
            d="$HOME/research-desk-$n"; n=$((n + 1))
            [[ -e "$d" ]] || free+=("$(short "$d")")
        done
        leave "No desk is made."
        for d in "${free[@]}"; do opt "$d" "A new folder; the desk is made in it with a git repo of its own."; done
        q desk-new "New desk" "A new desk is made in a new or empty folder and keeps every paper record and request there (now: $desk). Where should the new desk go? Type another path as Other."
    fi
    if want fetch; then
        now="${fetch:-a new desk opens direct links}"
        [[ "$now" != neither ]] || now="worded another way in the desk's rules.md, which only a hand edit changes"
        leave "The rule stays as it is; a new desk opens direct links."
        opt "Direct to the PDF" "Where a direct link exists, attended or not. The browser may save the file by itself, with no save pressed."
        opt "Landing pages only" "The desk opens the paper's landing page, and you press save for every paper."
        q fetch "Desk browser" "The desk's browser rule is a line of the desk's own rules.md that decides which page it opens for a paper (now: $now). When the desk fetches a paper, how should it open the pages in the browser?"
    fi
    if want style; then
        leave "The style file says nothing about tone."
        opt "Plain and short" "Few words, no pleasantries beyond the greeting."
        opt "Warm" "Friendly, with a line of courtesy where it fits."
        opt "Formal" "Full sentences and titles, no contractions."
        q style-tone "Tone" "The tone is the first rule of the email style file, and every draft follows it. Which tone should your drafts have? Describe another as Other."
        leave "The style file says nothing about the greeting."
        opt "Hi <first name>," "Every draft opens this way."
        opt "Hello <first name>," "Every draft opens this way."
        opt "Dear <name>," "Every draft opens this way."
        q style-greeting "Greeting" "The greeting is the first line of every draft. How should your drafts open? Type another as Other."
        leave "The style file says nothing about the sign-off."
        opt "Thanks," "Every draft closes this way, above your name."
        opt "Best," "Every draft closes this way, above your name."
        opt "Regards," "Every draft closes this way, above your name."
        q style-signoff "Sign-off" "The sign-off is the last line of every draft before your name. How should your drafts close? Type another as Other."
    fi
    if want style-file; then
        found=()
        files="$(find "$HOME" -mindepth 1 -maxdepth 3 \( -name '.*' -o -name node_modules -o -name AppData -o -name Library \) -prune -o -type f -iname '*email*style*.md' -print 2>/dev/null)"
        while IFS= read -r f; do
            [[ -n "$f" && ! "$f" -ef "$style_file" ]] && found+=("$(short "$f")")
            ((${#found[@]} < 3)) || break
        done <<<"$files"
        now="no file"; [[ "$style" != found ]] || now="$style_file"
        leave "The email style stays as it is."
        if ((${#found[@]} > 0)); then
            for f in "${found[@]}"; do opt "$f" "This file is copied into the config dir as email-style.md."; done
            q style-file "Style file" "The file you name is copied into the config dir as the email style that email-draft follows (now: $now). Which file holds your style? Type another path as Other."
        else
            opt "Write one from a few answers instead" "Three more questions (tone, greeting, sign-off), then the file is written."
            q style-file "Style file" "The file you name is copied into the config dir as the email style that email-draft follows (now: $now). No .md file with email and style in its name was found in your home folder. Type the path of your file as Other, or write one from answers?"
        fi
    fi
fi

if [[ "$mode" == push ]]; then
    leave "The desk commits after every request and pushes nothing."
    opt "Push after each commit" "Changes the commit rule in the new desk's rules.md. Pushes work once you have set up a remote for the desk; until then the desk reports that it could not push."
    q push "Desk push" "The new desk commits after every request; pushing as well keeps a copy on a remote, which you set up yourself (now: commit only). Should the desk push after each commit?"
fi

# --- the settings keys, in the order of the skill's table
# setting <group> <key> <header> <what the key does> [<value> <what it does>]...
setting() {
    local g="$1" key="$2" h="$3" what="$4" now="not chosen here, so the live settings decide" tail="Which value?"
    shift 4
    want "$g" || return 0
    [[ -z "${chosen[$key]+x}" ]] || now="${chosen[$key]} chosen here"
    leave "Nothing is written for this key."
    if (($# > 4)); then tail+=" For Claude Code's default, type default as Other."; fi
    while (($# > 1)); do opt "$1" "$2"; shift 2; done
    [[ "$tail" == *default* ]] || opt "Claude Code's default" "Removes the key from the live settings at the merge, so Claude Code's own default applies."
    q "$key" "$h" "\`$key\` $what (now: $now). $tail Type any other value as Other."
}
if [[ "$mode" == settings ]]; then
    setting attribution attribution "Attribution" "is the credit Claude Code adds to the commits and pull requests it makes" \
        none 'No credit line on commits or pull requests and no session link: {"commit":"","pr":"","sessionUrl":false}.'
    setting permission permissions.defaultMode "Permissions" "is the permission mode every session starts in, which decides what Claude does without asking" \
        acceptEdits "File edits are made without a prompt; other actions still ask." \
        plan "Sessions start in plan mode: Claude reads and plans, and changes nothing until you approve the plan." \
        auto "Sessions start in auto mode: Claude Code decides per action whether to ask, so fewer prompts reach you."
    setting model model "Model" "is the model a new session starts on" \
        opus "New sessions start on Opus, the larger model: more usage per message." \
        sonnet "New sessions start on Sonnet, the smaller model: less usage per message."
    setting model outputStyle "Output style" "is the way Claude writes its replies" \
        Explanatory "Claude adds short explanations of its choices as it works, so replies are longer." \
        Learning "Claude explains as it works and leaves small pieces for you to write yourself."
    setting notifications inputNeededNotifEnabled "Input notif" "decides whether Claude Code notifies you when a session waits for your input" \
        true "A notification each time a session waits for you." \
        false "No notification; you see it when you look at the session."
    setting notifications agentPushNotifEnabled "Agent push" "decides whether an agent may send a push notification to your devices" \
        true "Agents may send push notifications." \
        false "No push notification from an agent."
    setting housekeeping cleanupPeriodDays "Cleanup days" "is the number of days Claude Code keeps a session's transcript before deleting it" \
        60 "A transcript is deleted 60 days after its session's last activity." \
        90 "A transcript is deleted 90 days after its session's last activity." \
        36500 "Transcripts are kept for good, so their disk use grows."
    setting housekeeping autoCompactEnabled "Auto-compact" "decides whether a session compacts its context by itself as it fills" \
        false "No compaction by itself: you free context yourself before the limit, with /save then /clear."
    setting housekeeping autoUpdatesChannel "Channel" "is the release channel Claude Code updates itself from" \
        latest "Every release as it comes out." \
        stable "An older, more tested release; new features arrive later."
    setting appearance theme "Theme" "is the colour theme of Claude Code's interface" \
        dark "Light text on a dark background." \
        light "Dark text on a light background."
    setting appearance tui "Terminal UI" "is the way Claude Code draws its interface in the terminal" \
        fullscreen "The interface takes the whole terminal screen and scrolls inside itself."
    setting remote remoteControlAtStartup "Remote ctl" "decides whether every session turns on Remote Control as it starts, so you can follow and steer it from another device" \
        true "Every session starts with Remote Control on."
fi
emit
exit 0
