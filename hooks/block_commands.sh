#!/usr/bin/env bash
# PreToolUse hook for Bash, Monitor and PowerShell: blocks or confirms commands, and refuses commits and
# pushes that would land on main in a managed project's code repo. Monitor's command runs in the Bash
# shell and is read as Bash's is. A PowerShell command (tool_name PowerShell) is read through
# PowerShell's quoting and escapes, then judged by the same rules.
#
#     echo '{"cwd":"C:\\Users\\me\\proj","tool_input":{"command":"git push"}}' | bash block_commands.sh
#
# Exit 2 + stderr = blocked; exit 0 = allowed, with JSON on stdout when the command writes to a remote:
# an "ask" decision under PUSH_WARN=ask, or under PUSH_WARN=notice the NOTICE as `additionalContext`
# (which Claude Code puts in the model's context; a hook's stderr on exit 0 reaches only the debug log)
# and as `systemMessage` (shown to the user). No interpreter to parse the payload: allowed (fails open);
# an interpreter whose parse fails: an "ask" decision. In a subagent's call (agent_id in the payload)
# each "ask" is a "deny" instead, its reason the ask's plus a hint line (for a delete: scratch.sh).
#
# Each segment of the command (split on && || ; | & newlines, parentheses and backticks, outside
# quotes) is judged on its own, so an allowed `git status` never carries a `git push --force` past the
# BLOCK list. `cd` and git's -C, --git-dir and --work-tree are tracked, so a commit or push is judged
# in the repo it runs in. Text inside single quotes is data: `echo '$(git reset --hard)'` runs nothing.
# ASK: a command that destroys work by accident but may be wanted (a recursive delete outside temp,
# discarding changes or branch -D outside a temp repo, destructive gh) is an "ask" prompt naming it, never blocked. BLOCK
# beats ASK beats WARN; one prompt names every segment that asks.
# Lists: the defaults below, plus ALLOW|BLOCK|WARN|ASK <regex> lines from <project>/.claude/commands.conf.

set -uo pipefail

IFS= read -r -d '' PAYLOAD || true    # the read builtin: $(cat) would cost a process on every call

B='(^|[^[:alnum:]_./-])'
# `${B}git` plus git's global options, which sit between `git` and its subcommand: -C and -c take the
# next word, these long ones take it or `=value`, and every other one stands alone. A segment that
# runs git is also matched in its canonical form (`git <sub> <args>`, see git_words), so this prefix
# only matters where git is not the segment's command word (`xargs git -C x push -f`).
G="${B}git(\.exe)?([[:space:]]+(-[Cc][[:space:]]+[^[:space:]]+|--(git-dir|work-tree|namespace|config-env|super-prefix|attr-source)[[:space:]]+[^[:space:]]+|-[-A-Za-z]+(=[^[:space:]]*)?))*[[:space:]]+"
# The options a package tool takes before `publish`: one of those whose next word is its value (a
# workspace, a folder), or any other on its own.
PUBOPT='([[:space:]]+((-w|--workspace|-F|--filter|--prefix|-C|--cwd|--dir|--directory|--project|--manifest-path)[[:space:]]+[^[:space:]]+|-[^[:space:]]+))*'
# A clean with -n or --dry-run deletes nothing, whatever else it is given; a word after `--` is a path.
ALLOW=("${G}(status|log|diff|show|remote|push[[:space:]]+--dry-run)"
       "${G}clean([[:space:]]+([^-[:space:]][^[:space:]]*|-[^-[:space:]][^[:space:]]*|--[^[:space:]]+))*[[:space:]]+(-[[:alpha:]]*n[[:alpha:]]*|--dry-run)([[:space:]]|$)"
       "${B}(cargo|npm|pnpm|poetry|uv)${PUBOPT}[[:space:]]+publish[[:space:]]+--dry-run")
BLOCK=("${G}push.*(--force|--force-with-lease|[[:space:]]-[[:alnum:]]*f[[:alnum:]]*([[:space:]]|$)|[[:space:]]\+[^[:space:]]+)"
       "${G}reset([[:space:]]+[^[:space:]]+)*[[:space:]]+--hard"
       "${G}clean([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[[:alpha:]]*f|--force)"
       "${B}(cargo|npm|pnpm|yarn|poetry|uv)${PUBOPT}[[:space:]]+publish"
       "${B}gem[[:space:]]+push"
       "${B}twine[[:space:]]+upload")
WARN=("${G}push([^[:alnum:]_-]|$)")
# Destructive by accident but sometimes wanted: allowed only after the user approves the prompt. ASK_WHY[i]
# names what ASK[i] destroys. A recursive delete (rm_tree) and a staged-only `git restore` are judged below.
ASK=("${G}checkout([[:space:]]+[^[:space:]]+)*[[:space:]]+(--|\.)([[:space:]]|$)"
     "${G}checkout([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[[:alpha:]]*f[[:alpha:]]*|--force)([[:space:]]|$)"
     "${G}switch([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[[:alpha:]]*f[[:alpha:]]*|--force|--discard-changes)([[:space:]]|$)"
     "${G}push([[:space:]]+[^[:space:]]+)*[[:space:]]+(--mirror|--delete|--prune|-[[:alnum:]]*d[[:alnum:]]*|:[^[:space:]]+)([[:space:]]|$)"
     "${G}restore([^[:alnum:]_-]|$)"
     "${G}stash[[:space:]]+(drop|clear)([^[:alnum:]_-]|$)"
     "${G}branch([[:space:]]+[^[:space:]]+)*[[:space:]]+-[[:alpha:]]*D"
     "${G}branch([[:space:]]+[^[:space:]]+)*[[:space:]]+-[[:lower:]]*(d[[:lower:]]*f|f[[:lower:]]*d)"
     "${G}branch([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[[:lower:]]*d|--delete)([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[[:lower:]]*f|--force)"
     "${G}branch([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[[:lower:]]*f|--force)([[:space:]]+[^[:space:]]+)*[[:space:]]+(-[[:lower:]]*d|--delete)"
     "${B}gh(\.exe)?[[:space:]]+repo[[:space:]]+delete"
     "${B}gh(\.exe)?[[:space:]]+pr[[:space:]]+merge"
     "${B}gh(\.exe)?[[:space:]]+release[[:space:]]+delete"
     "${B}gh(\.exe)?[[:space:]]+api([[:space:]]+[^[:space:]]+)*[[:space:]]+(-X[[:space:]]*|--method([[:space:]]+|=))[Dd][Ee][Ll][Ee][Tt][Ee]([^[:alnum:]]|$)")
ASK_WHY=("discards uncommitted changes" "discards uncommitted changes" "discards uncommitted changes"
         "deletes or overwrites branches on the remote" "discards uncommitted changes" "drops stashed changes"
         "deletes a branch even if unmerged" "deletes a branch even if unmerged" "deletes a branch even if unmerged"
         "deletes a branch even if unmerged" "deletes a GitHub repository" "merges a pull request"
         "deletes a GitHub release" "sends DELETE to the GitHub API")
# The fast path's view of a recursive delete, in the lower-cased payload with JSON escapes undone: one of
# the delete words, and anywhere an option that could be -r, -R, --recursive, -Recurse or cmd's /s (a
# pipe from Get-ChildItem -Recurse puts it before the delete).
RM_FAST="(^|[^[:alnum:]_.-])(rm|rmdir|rd|del|erase|ri|remove-item)(\\.exe)?([^[:alnum:]_.-]|$)"
RM_FLAG="[[:space:]](--?[[:lower:]]*r|//?s([^[:alnum:]]|$))"
# The git subcommands the structural checks below act on: the main guard.
GUARDED_SUBS=(commit push)
# A subcommand word of git or of these tools that is built at run time (`git $'\x72eset'`, `git ${x}set`,
# `git $x`, a backquote) has no fixed spelling for a rule to match, so it is refused outright.
BUILT_TOOLS="gh cargo npm pnpm yarn uv poetry gem twine"
BUILT_CHARS="*[\$\\\\\'\"\`]*"
# The fast path's view of the same: in the lower-cased payload, one of these tools, its options (git's
# -c, and those built_word skips a value after, may take a word), then a word opening with `$` or a
# backquote, quoted or not.
BUILT_RE="(^|[^[:alnum:]_.-])(git|${BUILT_TOOLS// /|})(\\.exe)?([[:space:]]+((-c|-r|--repo|--prefix|--manifest-path|--cwd|--dir|--directory|--project|-f|--filter|-w|--workspace)[[:space:]]+[^[:space:]]+|-([^c[:space:]][^[:space:]]*|c[^[:space:]]+)?))*[[:space:]]+[\\\\\"']*[\$\`]"

# --- fast path: a command in which no rule's required word appears is allowed before Python starts
# (about half a second a call on Windows). Every form a rule is matched against is the command with
# quotes and escapes removed, split, or reduced to `git <sub> ...`, so a word in a form is a word of
# the payload once quotes, backslashes and backticks are dropped; case is ignored, as git_words does.

# req_words <ERE>: sets REQ to, per top-level alternative of <ERE>, the longest run of letters, digits
# and _ that every match contains (groups and bracket expressions passed over, a run cut before an
# optional character). Fails when an alternative has no such run.
req_words() {
    local re="$1" i=0 n=${#1} c depth=0 run="" best="" rest d
    REQ=""
    while :; do
        c="${re:i:1}"
        if (( i >= n )) || [[ "$c" == "|" && $depth -eq 0 ]]; then
            (( ${#run} > ${#best} )) && best="$run"
            [[ -n "$best" ]] || return 1
            REQ+=" ${best,,}"; best=""; run=""
            (( i >= n )) && break
            i=$((i + 1)); continue
        fi
        if [[ "$c" == [A-Za-z0-9_] ]]; then
            if (( depth == 0 )); then
                if [[ "${re:i+1:1}" == [?*\{] ]]; then
                    (( ${#run} > ${#best} )) && best="$run"; run=""
                else
                    run+="$c"
                fi
            fi
            i=$((i + 1)); continue
        fi
        (( ${#run} > ${#best} )) && best="$run"; run=""
        case "$c" in
            \\) i=$((i + 2)) ;;
            \[) i=$((i + 1))
                [[ "${re:i:1}" == "^" ]] && i=$((i + 1))
                [[ "${re:i:1}" == "]" ]] && i=$((i + 1))
                while (( i < n )) && [[ "${re:i:1}" != "]" ]]; do
                    if [[ "${re:i:2}" == "[:" || "${re:i:2}" == "[." || "${re:i:2}" == "[=" ]]; then
                        d="${re:i+1:1}]"; rest="${re:i+2}"
                        if [[ "$rest" == *"$d"* ]]; then rest="${rest#*"$d"}"; i=$((n - ${#rest})); else i=$n; fi
                    else
                        i=$((i + 1))
                    fi
                done
                i=$((i + 1)) ;;
            \() depth=$((depth + 1)); i=$((i + 1)) ;;
            \)) (( depth > 0 )) && depth=$((depth - 1)); i=$((i + 1)) ;;
            \{) rest="${re:i}"
                if [[ "$rest" == *"}"* ]]; then rest="${rest#*\}}"; i=$((n - ${#rest})); else i=$n; fi ;;
            *) i=$((i + 1)) ;;
        esac
    done
    REQ="${REQ# }"
}

# conf_walk <dir>: adds to CONFS every commands.conf the resolution in lib.sh could pick for <dir>: at
# or above it, and at or above the main checkout its .git file leads to. Fails on what it cannot read.
conf_walk() {
    local d="$1" g="" common
    while :; do
        [[ -f "$d/.claude/commands.conf" ]] && CONFS+=("$d/.claude/commands.conf")
        [[ "${d##*/}" == .claude && -f "$d/commands.conf" ]] && CONFS+=("$d/commands.conf")
        if [[ -f "$d/.git" && -z "$g" ]]; then
            IFS= read -r g < "$d/.git" || true
            g="${g%$'\r'}"; [[ "$g" == "gitdir: "* ]] || return 1
            g="${g#gitdir: }"; g="${g//\\//}"
            [[ "$g" == /* || "$g" == [A-Za-z]:* ]] || g="$d/$g"
            if [[ "$g" == */worktrees/* ]]; then common="${g%/worktrees/*}"; else common="$g"; fi
            conf_walk "${common%/*}" || return 1
        fi
        [[ "$d" == */* ]] || break
        d="${d%/*}"
    done
    return 0
}

IDLE_FIELD='"(description|cwd|transcript_path|session_id|permission_mode|hook_event_name|tool_use_id|agent_id|agent_type)"[[:space:]]*:[[:space:]]*"([^"\\]|\\.)*"'
fast_allow() {
    local p="${PAYLOAD,,}" q words="" re cwd conf line kind w seen="" f forms
    [[ "$PAYLOAD" =~ \\u00[4-7] ]] && return 1        # an escaped letter could spell a word
    # The fields that never run are dropped: a rule word in a description or a folder name would send
    # every harmless command through the parser. An unescaped quote in JSON only delimits a string, so
    # a match is a real key and its whole value, never text inside the command.
    while [[ "$p" =~ $IDLE_FIELD ]]; do p="${p/"${BASH_REMATCH[0]}"/}"; done
    # A backslash-newline joins the halves of a word where the shell reads it as a continuation, and
    # is a line break where it does not (a PowerShell path ending in \, bash after an escaped
    # backslash), so the payload is judged both ways.
    forms=("$p"); q="${p//[\\][\\][\\]n/}"; [[ "$q" == "$p" ]] || forms+=("$q")
    [[ "$PAYLOAD" == *"\$'"* || "$PAYLOAD" == *"\${"* ]] && return 1
    [[ -z "${GIT_DIR:-}${GIT_COMMON_DIR:-}${GIT_WORK_TREE:-}" ]] || return 1
    for f in "${forms[@]}"; do
        # A tool that opens a line stands behind the n of the escaped line break, which is no word
        # boundary, so a built word is also looked for with those escapes made blanks.
        q="${f//[\\][\\]/}"; q="${q//[\\][nrt]/ }"
        [[ "$f" =~ $BUILT_RE || "$q" =~ $BUILT_RE ]] && return 1
        q="${q//[\'\"\\\`]/}"
        [[ "$q" =~ $RM_FAST && "$q" =~ $RM_FLAG ]] && return 1
        [[ "$q" == *"]::delete"* || "$q" == *" -delete"* ]] && return 1
    done
    # A rule built on G needs only the words after it: scanning G six times would cost more than the
    # rest of this path together.
    for re in "${BLOCK[@]}" "${WARN[@]}" "${ASK[@]}"; do
        req_words "${re#"$G"}" || req_words "$re" || return 1
        words+=" $REQ"
    done
    words+=" ${GUARDED_SUBS[*]}"
    [[ "$PAYLOAD" =~ \"cwd\"[[:space:]]*:[[:space:]]*\"(([^\"\\]|\\.)*)\" ]] || return 1
    cwd="${BASH_REMATCH[1]//\\\\/\\}"; cwd="${cwd//\\//}"
    [[ -n "$cwd" && -d "$cwd" ]] || return 1
    CONFS=()
    conf_walk "$cwd" || return 1
    [[ -n "${CLAUDE_PROJECT_DIR:-}" ]] && { conf_walk "${CLAUDE_PROJECT_DIR//\\//}" || return 1; }
    for conf in ${CONFS[@]+"${CONFS[@]}"}; do
        [[ "$seen" == *"|$conf|"* ]] && continue
        seen+="|$conf|"
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line//$'\r'/}"; line="${line#"${line%%[![:space:]]*}"}"
            kind="${line%%[[:space:]]*}"; re="${line#"$kind"}"
            re="${re#"${re%%[![:space:]]*}"}"; re="${re%"${re##*[![:space:]]}"}"
            [[ "$kind" == BLOCK || "$kind" == WARN || "$kind" == ASK ]] || continue
            req_words "${re//\$\{B\}/$B}" || return 1
            words+=" $REQ"
        done < "$conf"
    done
    for f in "${forms[@]}"; do
        f="${f//[\'\"\\\`]/}"
        for w in $words; do [[ "$f" == *"$w"* ]] && return 1; done
    done
    return 0
}
fast_allow && exit 0

# shellcheck source=lib.sh
_here="${BASH_SOURCE[0]%/*}"; [[ "$_here" == "${BASH_SOURCE[0]}" ]] && _here=.
. "$_here/lib.sh"

# A subagent's call carries a non-empty agent_id. There an ask is refused instead (the deny form, whose
# reason reaches the model), with a hint the agent can act on: in a multi-agent run each ask lands on
# the user, mostly for a delete in the agent's own scratch folder that scratch.sh does unasked.
# A key spelled with unescaped quotes is a real key, never text inside the command.
DECISION=ask
[[ "$PAYLOAD" =~ \"agent_id\"[[:space:]]*:[[:space:]]*\"([^\"\\]|\\.)+\" ]] && DECISION=deny
# agent_hint <remedy>: sets HINT to the line that ends an agent's refusal. <remedy> is what the agent
# may do about it by itself, in whole sentences, or empty where only the user can lift it. The
# parser-failure path prints HINT unescaped, so a remedy given there holds nothing JSON escapes.
agent_hint() {
    local who=": it"
    [[ -n "$1" ]] && who=". $1 Anything else"
    HINT="Refused, not asked, since an agent runs this$who needs the user. Do not do it another way; report it in your result."
}
# scratch_sh: the scratch.sh beside this hook's own skills folder, spelled the Windows way there, as
# the file tools and Git Bash both read it; fails where a hooks folder was copied without it.
scratch_sh() {
    local h
    h="$(phys_dir "$_here")" || return 1
    h="${h%/*}/skills/scratch.sh"
    [[ -f "$h" ]] || return 1
    if is_windows && [[ "$h" =~ ^/([A-Za-z])(/.*)$ ]]; then h="${BASH_REMATCH[1]^^}:${BASH_REMATCH[2]}"; fi
    printf '%s\n' "$h"
}

# Line 1: the payload's cwd. Then one line per segment, its words joined by \x1f. shlex keeps quoted
# words whole; a command it cannot parse (an unbalanced quote in a heredoc) falls back to a plain split.
# The parse doubles as the interpreter probe: one Python start instead of two (each about a
# second for the Windows Store alias). No interpreter: allowed. An interpreter that fails the parse: ask.
# The parser goes to the interpreter on stdin, a NUL between it and the payload, and BOOT hands it the
# payload as RAW: Windows starts no process whose command line is over 32,767 characters.
PARSER='
import base64, json, re, shlex
try:
    d = json.loads(RAW.decode("utf-8", "replace"))
except Exception:
    d = {}
if not isinstance(d, dict):
    d = {}
cmd = (d.get("tool_input") or {}).get("command") or ""
cwd = d.get("cwd") or ""
# PowerShell escapes with the backtick, continues a line with backtick-newline, keeps a backslash
# literal (C:\x) and doubles a quote inside its own kind of string. Rewritten into the POSIX quoting
# shlex reads, so the same segments come out as from the bash spelling of the command.
def sq(s):
    return "\x27" + s.replace("\x27", "\x27\"\x27\"\x27") + "\x27"
def dq(s):
    return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
def ps_to_sh(c):
    out, i, n = [], 0, len(c)
    while i < n:
        ch = c[i]
        if ch == "@" and c[i + 1:i + 2] in ("\x27", "\"") and c[i + 2:i + 3] in ("\r", "\n"):
            q = c[i + 1]
            m = re.compile(r"\r?\n" + re.escape(q) + "@").search(c, i + 2)
            body = c[i + 2:m.start() if m else n].lstrip("\r\n")
            out.append(sq(body) if q == "\x27" else dq(body))
            i = m.end() if m else n; continue
        if ch == "`":
            if c.startswith("\r\n", i + 1):
                out.append(" "); i += 3; continue
            if c.startswith("\n", i + 1):
                out.append(" "); i += 2; continue
            out.append("\\" + c[i + 1:i + 2]); i += 2; continue
        if ch == "\\":
            out.append("\\\\"); i += 1; continue
        if ch in "\x27\"":
            j, buf = i + 1, []
            while j < n:
                e = c[j]
                if ch == "\"" and e == "`":
                    buf.append(c[j + 1:j + 2]); j += 2; continue
                if e == ch and c[j + 1:j + 2] == ch:
                    buf.append(ch); j += 2; continue
                if e == ch:
                    break
                buf.append(e); j += 1
            out.append(sq("".join(buf)) if ch == "\x27" else dq("".join(buf)))
            i = j + 1; continue
        out.append(ch); i += 1
    return "".join(out)
if d.get("tool_name") == "PowerShell":
    cmd = ps_to_sh(cmd)
# Heredoc bodies are data, not commands: drop them before segmenting, unless
# the pipeline that receives the heredoc runs a shell or evaluator, which executes the body.
# iex and Invoke-Expression are PowerShell evaluators; command words compare in lower case, since
# PowerShell and the Windows file system ignore case.
EVALS = {"eval", "iex", "invoke-expression"}
SHELLS = {"bash", "sh", "zsh", "dash", "ksh", "source", ".", "bash.exe", "sh.exe"} | EVALS
WRAPPERS = {"sudo", "command", "env", "exec", "time", "nohup", "!", "{", "do", "then", "else", "elif", "if", "while", "until"}
HD = re.compile(r"<<(-?)[ \t]*")
# hd_word(line, j): (terminator, quoted, end) for the word at line[j:] after a <<, built as bash builds
# it from its bare, quoted and escaped pieces (`EOF:1`, `E\x27O\x27F`, `E\OF`); None where it cannot be
# read to its end on this line, and the body is then judged as commands.
def hd_word(line, j):
    out, quoted, n = [], False, len(line)
    while j < n and line[j] not in " \t\r;&|()<>":
        ch = line[j]
        if ch == "\\":
            if j + 1 >= n:
                return None
            out.append(line[j + 1]); quoted = True; j += 2; continue
        if ch in "\x27\"":
            k = j + 1
            while k < n and line[k] != ch:
                k += 2 if ch == "\"" and line[k] == "\\" else 1
            if k >= n:
                return None
            out.append(line[j + 1:k] if ch == "\x27" else re.sub(r"\\([$`\"\\])", r"\1", line[j + 1:k]))
            quoted = True; j = k + 1; continue
        if ch == "`" or line.startswith("$(", j):
            return None
        out.append(ch); j += 1
    return ("".join(out), quoted, j) if out or quoted else None
# A (( still open where a << stands makes it a left shift (`$((1 << n))`), which opens no heredoc.
ARITH = re.compile(r"\(\((?:(?!\)\)).)*$")
def first_word(c):
    for w in c.split():
        if w in WRAPPERS or re.match(r"[A-Za-z_][A-Za-z0-9_]*=", w):
            continue
        return re.split(r"[/\\]", w)[-1].lower()
    return ""
# shell_form(words): how a shell segment takes its command: ("code", i) when `-c` names it (s[i] is
# the string), ("script", i) when s[i] is a script path, None otherwise (stdin, `-s`, eval, source).
# Only the options before the script count: `bash run.sh -c x` hands -c to run.sh. Redirections
# (`2>/dev/null`) are stepped over, since the shell removes them before it reads its arguments.
SCRIPT_SHELLS = SHELLS - EVALS - {"source", "."}
OPT_ARG = {"-o", "+o", "-O", "+O", "--rcfile", "--init-file", "-rcfile", "-init-file"}
# bash takes its long options behind one dash too, where their letters are no cluster of short ones.
# In a cluster (`-euo pipefail`) an o or O takes the next word as its value.
LONG1 = {"-login", "-noprofile", "-norc", "-posix", "-noediting", "-restricted", "-verbose", "-version", "-debugger",
         "-help", "-pretty-print", "-dump-strings", "-dump-po-strings", "-rcfile", "-init-file"}
REDIR = re.compile(r"^[<>&]+$")
def shell_form(s):
    i = 0
    while i < len(s) and (s[i] in WRAPPERS or re.match(r"[A-Za-z_][A-Za-z0-9_]*=", s[i])):
        i += 1
    if i >= len(s) or re.split(r"[/\\]", s[i])[-1].lower() not in SCRIPT_SHELLS:
        return None
    form, i = "script", i + 1
    while i < len(s):
        w = s[i]
        if REDIR.match(w):
            i += 2; continue
        if w.isdigit() and i + 1 < len(s) and REDIR.match(s[i + 1]):
            i += 1; continue
        if w in ("--", "-"):
            i += 1; break
        if w[:1] not in "-+":
            break
        short = not w.startswith("--") and w not in LONG1
        if short:
            if "c" in w[1:]:
                form = "code"
            if "s" in w[1:]:
                form = "stdin"
        i += 2 if w in OPT_ARG or (short and re.search("[oO]", w[1:])) else 1
    if form == "stdin" or i >= len(s):
        return None
    return (form, i)
# A shell given a script file runs that file, and its stdin (a heredoc, a pipe) is input for the
# script, not commands: `bash list.sh <<EOF` hands the body to list.sh. A word list that cannot be
# split counts as a shell reading stdin.
def sh_words(c):
    lx = shlex.shlex(c, posix=True, punctuation_chars="<>&|;()")
    lx.whitespace_split = True
    lx.commenters = ""
    return list(lx)
def runs_script(c):
    try:
        f = shell_form(sh_words(c))
    except ValueError:
        return False
    return bool(f) and f[0] == "script"
# stdin_shell(c): the command c runs its stdin: a shell or evaluator as the command word, or a shell
# behind a prefix word (`timeout 9 bash`), unless it is given a script. The prefixed shell is a parsed
# word of its own, so prose in a quoted argument that names one does not count, nor a redirect target.
def stdin_shell(c):
    if first_word(c) in SHELLS:
        return not runs_script(c)
    try:
        ws = sh_words(c)
    except ValueError:
        return False
    for k in range(1, len(ws)):
        if re.split(r"[/\\]", ws[k])[-1].lower() in SCRIPT_SHELLS and not REDIR.match(ws[k - 1]):
            f = shell_form(ws[k:])
            return not (f and f[0] == "script")
    return False
def feeds_shell(line, pos):
    right = re.split(r"&&|\|\||;", line[pos:])[0]
    # Split the left side with and without "(", so a "$(...)" argument does not hide the command word.
    for sep in (r"&&|\|\||;|(?<![|&>])&(?!&)|\(", r"&&|\|\||;|(?<![|&>])&(?!&)"):
        left = re.split(sep, line[:pos])[-1]
        if any(stdin_shell(c) for c in re.split(r"(?<!\|)\|(?!\|)", left + right)):
            return True
    return False
# cmd_word(words): first_word read from the parsed words, where a quoted assignment value is one word.
def cmd_word(s):
    for w in s:
        if w in WRAPPERS or re.match(r"[A-Za-z_][A-Za-z0-9_]*=", w):
            continue
        return re.split(r"[/\\]", w)[-1].lower()
    return ""
# A $( inside double quotes opens a fresh command, so a heredoc there (git commit -m "$(cat <<EOF ...)")
# is one too: subs holds, per such $( still open, its count of unclosed ( before the ) that ends it.
# A body whose terminator is unquoted expands $( and backquotes, so one that holds either is kept.
def strip_heredocs(cmd):
    lines, out, i, q, subs = cmd.split("\n"), [], 0, None, []
    while i < len(lines):
        line = lines[i]; i += 1
        pend, j, n = [], 0, len(line)
        while j < n:
            c = line[j]
            if q:
                if c == "\\" and q == "\"":
                    j += 2; continue
                if q == "\"" and line.startswith("$(", j):
                    subs.append(0); q = None; j += 2; continue
                if c == q:
                    q = None
                j += 1; continue
            if c == "\\":
                j += 2; continue
            if subs and c == "(":
                subs[-1] += 1
            if subs and c == ")":
                if subs[-1] == 0:
                    subs.pop(); q = "\""; j += 1; continue
                subs[-1] -= 1
            if c in "\x27\"":
                q = c; j += 1; continue
            if c == "#" and (j == 0 or line[j - 1] in " \t;&|("):
                break
            if line.startswith("<<", j):
                m = None if ARITH.search(line[:j]) else HD.match(line, j)
                w = m and hd_word(line, m.end())
                if w:
                    pend.append((w[0], m.group(1) == "-", feeds_shell(line, j), not w[1]))
                    j = w[2]; continue
                j += 2; continue
            j += 1
        out.append(line)
        # Inside a $( ) bash also ends the body at the terminator glued to the ) that closes it (`EOF)`),
        # so that line ends it here too and what follows the terminator is read again as commands. A body
        # that never meets its terminator is kept: where bash reads no heredoc at all (a << inside nested
        # quotes) or another terminator, dropping it would hide the rest of the command.
        for term, tabs, keep, expands in pend:
            body, ended = [], False
            while i < len(lines):
                ln = lines[i]; i += 1
                t = (ln.lstrip("\t") if tabs else ln).rstrip("\r")
                if t == term or t.startswith(term + ")"):
                    lines[i:i] = [t[len(term):]] if t != term else []
                    ended = True; break
                body.append(ln)
            if keep or not ended or (expands and re.search(r"\$\(|`", "\n".join(body))):
                out += body
    return "\n".join(out)
cmd = strip_heredocs(cmd)
# Inside single quotes nothing runs, so a `$(` or backtick there is text (echo \x27$(git reset --hard)\x27).
# Each becomes a stand-in that word() does not read as a substitution and flat() turns back. The scan
# follows bash quoting (escapes, double quotes, $\x27...\x27, comments); a command whose quoting it cannot
# follow exactly (a backtick outside single quotes, a $( or ${ inside double quotes, whose nested
# quotes bash reads afresh, or an unbalanced quote) is left as written and judged as before. A `$` or
# backtick behind a backslash outside single quotes is text too (echo "\`git reset --hard\`").
SQ_DOLLAR, SQ_TICK = "\x01", "\x02"
def unmark(c):
    return c.replace(SQ_DOLLAR, "$").replace(SQ_TICK, "`")
def escaped(c, i):
    return "\\" + {"$": SQ_DOLLAR, "`": SQ_TICK}.get(c[i + 1:i + 2], c[i + 1:i + 2])
# Outside quotes, the words from a \` to the next \`, or from a \$( to its ), are text that bash never
# runs (\$( is a syntax error), so they become one word, as a quoted one does. A character that could
# end the word or start a command inside it leaves the text as written.
SPAN_TEXT = re.compile(r"[^;&|<>()\x27\"$`\\#\r\n]*")
def text_span(c, i):
    if c.startswith("\\`", i):
        j, opener, close, closer = i + 2, "\\" + SQ_TICK, "\\`", "\\" + SQ_TICK
    elif c.startswith("\\$(", i):
        j, opener, close, closer = i + 3, "\\" + SQ_DOLLAR + "\\(", ")", "\\)"
    else:
        return None
    m = SPAN_TEXT.match(c, j)
    if not c.startswith(close, m.end()):
        return None
    return opener + re.sub(r"([ \t])", r"\\\1", m.group()) + closer, m.end() + len(close)
def mark_single(c):
    out, i, n, q = [], 0, len(c), None
    while i < n:
        ch = c[i]
        if q in ("\x27", "$"):
            if q == "$" and ch == "\\":
                out.append(c[i:i + 2]); i += 2; continue
            if ch == "\x27":
                q = None; out.append(ch)
            elif ch == "$" and c[i + 1:i + 2] == "(":
                out.append(SQ_DOLLAR)
            elif ch == "`":
                out.append(SQ_TICK)
            else:
                out.append(ch)
            i += 1; continue
        if q == "\"":
            if ch == "\\":
                out.append(escaped(c, i)); i += 2; continue
            if ch == "`" or (ch == "$" and c[i + 1:i + 2] in ("(", "{")):
                return c
            if ch == "\"":
                q = None
            out.append(ch); i += 1; continue
        if ch == "\\":
            span = text_span(c, i)
            if span:
                out.append(span[0]); i = span[1]; continue
            out.append(escaped(c, i)); i += 2; continue
        if ch == "`":
            return c
        if ch == "#" and (i == 0 or c[i - 1] in " \t\r\n;&|()<>"):
            j = c.find("\n", i)
            j = n if j < 0 else j
            out.append(c[i:j]); i = j; continue
        if ch == "$" and c[i + 1:i + 2] == "\x27":
            q = "$"; out.append("$\x27"); i += 2; continue
        if ch in "\x27\"":
            q = ch
        out.append(ch); i += 1
    return c if q else "".join(out)
# A backslash-newline outside single quotes is dropped, as bash drops it, so an option on the
# continued line stays in its segment. Comments end at the newline whatever precedes it, and lose
# their quotes and backslashes, which the split would otherwise pair with ones on a later line
# (ls # it\x27s<NL>git reset --hard # don\x27t).
def join_lines(c):
    out, i, n, q = [], 0, len(c), None
    while i < n:
        ch = c[i]
        if q == "\x27":
            if ch == "\x27":
                q = None
            out.append(ch); i += 1; continue
        if ch == "\\":
            if c.startswith("\n", i + 1):
                i += 2; continue
            if c.startswith("\r\n", i + 1):
                i += 3; continue
            out.append(c[i:i + 2]); i += 2; continue
        if q == "$":
            if ch == "\x27":
                q = None
            out.append(ch); i += 1; continue
        if q is None and ch == "#" and (i == 0 or c[i - 1] in " \t\r\n;&|()<>"):
            j = c.find("\n", i)
            j = n if j < 0 else j
            out.append(re.sub(r"[\x27\"`\\]", "", c[i:j])); i = j; continue
        if q is None and ch == "$" and c[i + 1:i + 2] == "\x27":
            q = "$"; out.append("$\x27"); i += 2; continue
        if ch == "\x27" and q is None:
            q = "\x27"
        elif ch == "\"":
            q = "\"" if q is None else None
        out.append(ch); i += 1
    return "".join(out)
seps = set(";&|()`\n")
def flat(s):
    return unmark(s).replace("\r", " ").replace("\n", " ").replace("\x1f", " ")
# A backquote where the subcommand of git (or of a tool whose subcommands the rules name) belongs runs
# first and supplies that word, so the segment keeps the backquote as its subcommand for the shell
# side to refuse.
BUILT_TOOLS = {"git", "gh", "cargo", "npm", "pnpm", "yarn", "uv", "poetry", "gem", "twine"}
# The options of these tools that take the next word as their value, which is not the subcommand.
TOOL_OPT_ARG = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env", "--super-prefix", "--attr-source",
                "-R", "--repo", "--prefix", "--manifest-path", "--cwd", "--dir", "--directory", "--project",
                "-F", "--filter", "-w", "--workspace"}
def wants_sub(cur):
    i = 0
    while i < len(cur) and (cur[i] in WRAPPERS or re.match(r"[A-Za-z_][A-Za-z0-9_]*=", cur[i])):
        i += 1
    if i >= len(cur) or re.sub(r"\.(exe|cmd)$", "", re.split(r"[/\\]", cur[i])[-1].lower()) not in BUILT_TOOLS:
        return False
    j = i + 1
    while j < len(cur):
        if cur[j] in TOOL_OPT_ARG:
            j += 2
        elif cur[j].startswith("-"):
            j += 1
        else:
            return False
    return True
# A cd inside ( ), $( ) or a string another shell runs ends with it. Each end is a segment of its own
# that holds no command: the shell side keeps the dir from OPEN and returns to it at CLOSE.
OPEN, CLOSE = ["\x1c("], ["\x1c)"]
# quoted_subs(word): the texts of the $( ) and backquotes in a word of the split. Outside quotes the
# split cuts at ( and the backquote, so these come from double quotes, where they run all the same.
def quoted_subs(t):
    out, i, n = [], 0, len(t)
    while i < n:
        if t[i] == "\\":
            i += 2; continue
        if t[i] == "`":
            j = t.find("`", i + 1)
            j = n if j < 0 else j
            out.append(t[i + 1:j]); i = j + 1; continue
        if t.startswith("$(", i):
            j, depth, q = i + 2, 0, None
            while j < n:
                ch = t[j]
                if q:
                    q = None if ch == q else q
                elif ch == "\\":
                    j += 1
                elif ch in "\x27\"":
                    q = ch
                elif ch == "(":
                    depth += 1
                elif ch == ")":
                    if depth == 0:
                        break
                    depth -= 1
                j += 1
            out.append(t[i + 2:j]); i = j + 1; continue
        i += 1
    return [s for s in out if s.strip()]
def segment(cmd):
    cmd = mark_single(join_lines(unmark(cmd)))
    segs, cur = [], []
    try:
        lx = shlex.shlex(cmd, posix=True, punctuation_chars=";&|()`<>\n")
        lx.whitespace = " \t\r"
        lx.whitespace_split = True
        lx.commenters = ""
        for t in lx:
            if t and set(t) <= seps:
                if "`" in t and wants_sub(cur):
                    cur.append("`")
                segs.append(cur); cur = []
                segs += [OPEN if ch == "(" else CLOSE for ch in t if ch in "()"]
            else:
                for sub in quoted_subs(t):
                    segs += [OPEN] + segment(sub) + [CLOSE]
                cur.append(t)
        segs.append(cur)
    except ValueError:
        segs = [p.split() for p in re.split(r"&&|\|\||[;&|()`\n]", cmd)]
    return segs
# wrapped(words): (code, is_powershell) for the command string a PowerShell or cmd segment runs
# (`powershell -Command "..."`, `pwsh -c ...`, `cmd /c ...`), the PowerShell kind rewritten as
# ps_to_sh does; None when it runs a script file or reads stdin. Windows PowerShell runs its first
# plain argument as a command, pwsh as a script path. A parameter name may be cut to any prefix.
PS_WORDS = {"powershell", "powershell.exe", "pwsh", "pwsh.exe"}
PS_OPT_ARG = (("executionpolicy", 2), ("ep", 2), ("windowstyle", 1), ("version", 1), ("workingdirectory", 2),
              ("wd", 2), ("configurationname", 3), ("settingsfile", 2), ("inputformat", 3), ("outputformat", 1),
              ("psconsolefile", 2), ("custompipename", 2))
def ps_param(p, name, least):
    return len(p) >= least and name.startswith(p)
def wrapped(s):
    i = 0
    while i < len(s) and (s[i] in WRAPPERS or re.match(r"[A-Za-z_][A-Za-z0-9_]*=", s[i])):
        i += 1
    if i >= len(s):
        return None
    fw, rest = re.split(r"[/\\]", s[i])[-1].lower(), s[i + 1:]
    if fw in ("cmd", "cmd.exe"):
        for j, w in enumerate(rest):
            if re.fullmatch(r"//?[cCkK]", w):
                return " ".join(rest[j + 1:]), False
            if not w.startswith("/"):
                return None
        return None
    if fw not in PS_WORDS:
        return None
    j = 0
    while j < len(rest) and rest[j][:1] in ("-", "/") and rest[j] not in ("-", "/"):
        p = rest[j].lstrip("-/").lower()
        if ps_param(p, "command", 1):
            code = rest[j + 1:]
            return None if code[:1] == ["-"] else (ps_to_sh(" ".join(code)), True)
        if p == "ec" or ps_param(p, "encodedcommand", 1):
            try:
                return ps_to_sh(base64.b64decode(rest[j + 1]).decode("utf-16-le")), True
            except Exception:
                return None
        if ps_param(p, "file", 1):
            return None
        j += 2 if any(ps_param(p, n, k) for n, k in PS_OPT_ARG) else 1
    if j >= len(rest) or rest[j] == "-" or fw.startswith("pwsh"):
        return None
    return ps_to_sh(" ".join(rest[j:])), True
# as_shell(words): a shell behind a prefix word (`timeout 30 bash -c ...`, `xargs sh -c ...`, `find
# -exec sh -c ...`) runs its string all the same: the segment from that shell on, else the segment as
# it is. Behind a prefix only a shell given a string counts, so `which bash` unseals no quoted text.
RUNNERS = SCRIPT_SHELLS | PS_WORDS | {"cmd", "cmd.exe"}
def as_shell(s):
    if not s or cmd_word(s) in SHELLS or wrapped(s):
        return s
    for k in range(1, len(s)):
        if re.split(r"[/\\]", s[k])[-1].lower() in RUNNERS:
            t = s[k:]
            if (shell_form(t) or ("",))[0] == "code" or wrapped(t):
                return t
    return s
# trap_parts(words): (action, signals) of a trap, whose action string the shell runs later as eval
# runs its string; None for any other command, or a trap that only lists (-p, -l).
def trap_parts(s):
    i = 0
    while i < len(s) and (s[i] in WRAPPERS or re.match(r"[A-Za-z_][A-Za-z0-9_]*=", s[i])):
        i += 1
    if i >= len(s) or s[i] != "trap":
        return None
    rest = s[i + 1:]
    while rest and rest[0][:1] == "-" and rest[0] != "-":
        rest, opt = rest[1:], rest[0]
        if opt == "--":
            break
    return (rest[0], [x.upper() for x in rest[1:]]) if rest else None
# The string a shell runs (`bash -c '...'`, `eval ...`, `pwsh -c ...`) is a command of its own: its
# segments are added so the git checks (BLOCK_MAIN, push_to_main) see a `git push origin HEAD` inside
# it too. Each segment carries whether PowerShell runs it, which decides how rm reads its options.
def expand(segs, ps, depth=0):
    out = []
    for s in segs:
        if ps and s in (OPEN, CLOSE):    # PowerShell runs ( ) in the session itself, so a cd there stays
            continue
        out.append((ps, s))
        if not s or depth > 3:
            continue
        s = as_shell(s)
        fw = cmd_word(s)
        if fw in EVALS:
            out += expand(segment(" ".join(s[1:])), fw != "eval", depth + 1)
        elif fw in SHELLS:
            form = shell_form(s)
            if form and form[0] == "code":
                out += [(False, OPEN)] + expand(segment(s[form[1]]), False, depth + 1) + [(False, CLOSE)]
        elif trap_parts(s) and not ps:
            out += [(False, OPEN)] + expand(segment(trap_parts(s)[0]), False, depth + 1) + [(False, CLOSE)]
        else:
            w = wrapped(s)
            if w:
                out += [(False, OPEN)] + expand(segment(w[0]), w[1], depth + 1) + [(False, CLOSE)]
    return out
# A variable set to a literal path by an assignment that always runs before the steps after it names
# that path in those steps, so `S=/tmp/x; rm -rf "$S/t"` is judged as `rm -rf /tmp/x/t`. Such an
# assignment stands alone at the top level of the command, outside any if, loop, { }, ( ) or function
# body, reached through ; a newline & or &&, and followed by ; a newline && or the end. A value may be
# quoted, built from names bound before it (X="$S/n"), a fresh $(mktemp ...) folder, or $(cygpath
# <literal>). A value holding a blank or a glob character is not bound: unquoted, the shell would split
# or expand it. An assignment that an earlier step of its && run can skip (any step but another
# assignment, or a || before it), or whose own value can fail (mktemp, cygpath), leaves the name unset
# for what runs after a later ; so from it on the command must be one && chain. Nothing is bound when
# the name appears anywhere else as a word (S=, for S, read S, export S, a function body), when case or
# a nameref is used, or when an evaluator, a sourced file or a shell given a string runs; a shell given
# a script file runs in its own process and cannot change these names.
LIT = r"(?:\"[^\"$`\\]*\"|\x27[^\x27]*\x27|[^\s;&|()<>`$\x27\"\\]+)"
WINLIT = r"(?:\"[^\"$`]*\"|\x27[^\x27]*\x27|[^\s;&|()<>`$\x27\"]+)"
SUBST = r"\$\((?:mktemp(?:[ \t]+[\w./=%-]+)*|cygpath[ \t]+-[umw][ \t]+" + WINLIT + r")[ \t]*\)"
VAL = r"(?:\"" + SUBST + r"\"|" + SUBST + r"|\"[^\"`\\]*\"|\x27[^\x27]*\x27|[^\s;&|()<>`\x27\"\\]+)"
ASSIGN = r"[A-Za-z_]\w*=" + VAL
FULL = re.compile(r"\s*(?:" + ASSIGN + r"[ \t]+)*" + ASSIGN + r"\s*$")
OPENS, CLOSES = {"if", "for", "while", "until", "select", "{"}, {"fi", "done", "}"}
STARTERS = {"then", "do", "else", "elif", "!", "time"} | OPENS
WORD = re.compile(r"(?:\\.|[^\s;&|()<>\x27\"`\\])+")
def top_statements(c):
    """(text, separator before, separator after, start, end) for each statement at the top level of c."""
    out, stack, kw, i, n, start, before, at_start = [], [], 0, 0, len(c), 0, "", True
    while i < n:
        ch, top = c[i], (stack[-1] if stack else "")
        if top == "\x27":
            if ch == "\x27":
                stack.pop()
            i += 1; continue
        if ch == "\\":
            i += 2; at_start = False; continue
        if top == "\"":
            if ch == "\"":
                stack.pop()
            elif c.startswith("$(", i):
                stack.append("("); i += 2; continue
            elif ch == "`":
                stack.append("`")
            i += 1; continue
        if ch == "`" and top == "`":
            stack.pop(); i += 1; continue
        if ch == "#" and (i == 0 or c[i - 1] in " \t\n;&|()"):
            j = c.find("\n", i); i = n if j < 0 else j; continue
        if c.startswith("$\x27", i):
            j = i + 2
            while j < n and c[j] != "\x27":
                j += 2 if c[j] == "\\" else 1
            i, at_start = j + 1, False; continue
        if ch in "\x27\"`(":
            stack.append(ch); i += 1; at_start = False; continue
        if ch == ")":
            if top == "(":
                stack.pop()
            i += 1; continue
        if stack:
            i += 1; continue
        if ch in ";|&\n" and not (ch == "&" and ((i and c[i - 1] in "<>") or c.startswith(">", i + 1))):
            sep = c[i:i + 2] if c[i:i + 2] in ("&&", "||", ";;", "|&") else ch
            if kw == 0:
                out.append((c[start:i], before, sep, start, i)); start, before = i + len(sep), sep
            i += len(sep); at_start = True; continue
        if ch in " \t":
            i += 1; continue
        m = WORD.match(c, i)
        w = m.group() if m else ch
        if at_start:
            if w in OPENS:
                kw += 1
            elif w in CLOSES:
                kw = max(kw - 1, 0)
        at_start = at_start and w in STARTERS
        i += len(w)
    out.append((c[start:], before, "", start, n))
    return out
# A trap on EXIT runs after every step, so no step reads a name it sets; one on another signal (DEBUG
# runs before each step) is a string that runs among them.
def runs_string(s):
    s = as_shell(s)
    w, t = cmd_word(s), trap_parts(s)
    return w in EVALS or w in ("source", ".") or bool(wrapped(s)) or (w in SHELLS and (shell_form(s) or ("",))[0] != "script") \
        or bool(t and any(x not in ("EXIT", "SIGEXIT", "0") for x in t[1]))
def bound_value(v, binds):
    v = v.strip("\"") if v.startswith("\"$(") else v
    if v.startswith("$(mktemp"):
        return "/tmp/mktemp-new"
    m = re.match(r"\$\(cygpath[ \t]+-([umw])[ \t]+(.*?)[ \t]*\)$", v)
    if m:
        v = m.group(2).strip("\"\x27").replace("\\", "/")
        if m.group(1) == "u" and re.match(r"[A-Za-z]:/", v):
            v = "/" + v[0].lower() + v[2:]
    elif v.startswith("\x27"):
        v = v.strip("\x27")
    else:
        v = re.sub(r"\$(?:\{(\w+)\}|([A-Za-z_]\w*))", lambda r: binds.get(r.group(1) or r.group(2), r.group(0)), v.strip("\""))
    return None if not v or re.search(r"[\s*?\[$`]", v) else v
def bind_text(c, top):
    if d.get("tool_name") == "PowerShell" or any(s and runs_string(s) for s in top) \
            or re.search(r"(^|[\s;&|(])(case|(declare|local|typeset)[ \t]+-\w*n)\b",
                         re.sub(r"\x27[^\x27]*\x27|\"(?:\\.|[^\"\\])*\"", " ", c)):
        return c
    st, cands, guard = top_statements(c), [], False
    for k, (text, before, after, s0, s1) in enumerate(st):
        text = re.sub(r"(^|[ \t])#[^\n]*", "", text)
        if before in ("", ";", "\n", "&"):
            guard = False
        if before not in ("", ";", "\n", "&", "&&") or not FULL.match(text) or after not in ("", ";", "\n", "&&"):
            guard = True
            continue
        if (guard or "$(" in text) and any(a not in ("", "&&", "|", "|&") for _, _, a, _, _ in st[k:]):
            guard = True
            continue
        guard = guard or "$(" in text
        cands += [(n, v, s0, s1) for n, v in re.findall(r"([A-Za-z_]\w*)=(" + VAL + r")", text)]
    binds, subs, names = {}, [], [n for n, _, _, _ in cands]
    for n, v, s0, s1 in cands:
        if names.count(n) > 1 or re.search(r"(^|[\s;&|(])" + n + r"(\+?=|[\s;&|)]|$)", c[:s0] + " " + c[s1:]):
            continue
        val = bound_value(v, binds)
        if val:
            binds[n] = val; subs.append((s1, n, val))
    for off, n, val in sorted(subs, reverse=True):
        ref = re.compile(r"\$(?:\{" + n + r"\}|" + n + r"(?!\w))")
        c = c[:off] + ref.sub(lambda r: val, c[off:])
    return c
top = segment(cmd)
# A relative path names a place under the last cd only when every cd ran in this shell and none can be
# skipped: one && chain with no subshell, pipe, substitution or shell running a string. A mktemp or
# cygpath substitution changes no dir, so it does not count.
CHAIN = d.get("tool_name") != "PowerShell" and not re.search(r";|\||(?<![&>])&(?![&>])|\n|[()`]", re.sub(SUBST, "", cmd.strip())) \
    and not any(cmd_word(s) in SHELLS or wrapped(s) for s in map(as_shell, top) if s)
segs = expand(segment(bind_text(cmd, top)), d.get("tool_name") == "PowerShell")
# A quoted word with spaces ("git reset --hard" as an argument of echo, printf or commit -m) is data:
# its spaces become \x1e so no pattern reads it as a command, unless a shell or evaluator anywhere in
# the command could run it (bash -c, a pipe into sh, eval, pwsh -c), in which case every word is
# scanned. A shell given a script file runs only that file, so it unseals nothing.
shelly = any((cmd_word(s) in SHELLS and (shell_form(s) or ("",))[0] != "script") or wrapped(s) for s in (as_shell(x) for _, x in segs if x))
def word(t):
    live = "$(" in t or "`" in t    # a substitution inside double quotes runs; marked ones do not
    t = flat(t)
    if shelly or live:
        return t
    return re.sub(r"[ ]+", "\x1e", t)
# What a script receives after its path (`bash run.sh x "git reset --hard"`, `sh x.sh git push -f`)
# is its data whether quoted or not: joined into one word by \x1e so no pattern reads a command in it.
# A substitution among the arguments runs in this shell, so it stays a word of its own, and so does
# each word from a process substitution (<(...), >(...)) on, which runs up to the ) that ends the segment.
PSUB = re.compile(r"[<>]+\(")
def data_words(args):
    out, data = [], []
    for k, t in enumerate(args):
        if PSUB.fullmatch(t):
            return out + (["\x1e".join(data)] if data else []) + [word(x) for x in args[k:]]
        live = "$(" in t or "`" in t
        t = flat(t)
        if live:
            if data:
                out.append("\x1e".join(data)); data = []
            out.append(t)
        else:
            data.append(re.sub(r"[ ]+", "\x1e", t))
    if data:
        out.append("\x1e".join(data))
    return out
# A segment PowerShell runs is printed behind \x1d.
print(flat(cwd) + ("\x1c" if CHAIN else ""))
for ps, s in segs:
    if not s:
        continue
    form = shell_form(s)
    if form and form[0] == "script":
        i = form[1] + (0 if PSUB.fullmatch(s[form[1]]) else 1)
        line = "\x1f".join([word(t) for t in s[:i]] + data_words(s[i:]))
    else:
        line = "\x1f".join(word(t) for t in s)
    print(("\x1d" if ps else "") + line)
'
BOOT='import sys; SRC, RAW = sys.stdin.buffer.read().split(bytes(1), 1); exec(compile(SRC.decode("utf-8"), "parser", "exec"))'
# The interpreter's own path is cached and tried first: `py` starts python.exe as a second process
# on each call. A cached path that is gone or fails is replaced by the next one that works.
# PYTHONIOENCODING: printed in a Windows code page, an arrow or a CJK character would crash the parse.
parsed="" cached="" parsed_ok="" crashed=""
PY_CACHE="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/.hook_python"
[[ -f "$PY_CACHE" ]] && { IFS= read -r cached < "$PY_CACHE"; [[ -x "$cached" ]] || cached=""; }
cands="python3 python py"; is_windows && cands="py python3 python"
for PY in ${cached:+"$cached"} $cands; do
    if parsed="$(printf '%s\0%s' "$PARSER" "$PAYLOAD" | PYTHONIOENCODING=utf-8 "$PY" -c "$BOOT" 2>/dev/null)"; then parsed_ok=1; break; fi
    parsed=""
    # An interpreter that starts but fails the parse met a command the parser cannot read: asked below.
    "$PY" -c 'import sys' >/dev/null 2>&1 && { crashed=1; break; }
done
if [[ -z "$parsed_ok" && -n "$crashed" ]]; then
    why="the command guard's parser failed on this command, so the guard could not judge it"
    if [[ "$DECISION" == deny ]]; then
        agent_hint "Write the command more plainly, so that the guard can read it."
        why+="\\n$HINT"
    fi
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"ASK: %s"}}\n' "$DECISION" "$why"
    exit 0
fi
if [[ -n "$parsed" && "$PY" != "$cached" && -d "${PY_CACHE%/*}" ]]; then
    exe="$(to_posix "$("$PY" -c 'import sys; sys.stdout.write(sys.executable)' 2>/dev/null)")"
    if [[ -n "$exe" && -x "$exe" ]]; then
        { printf '%s\n' "$exe" > "$PY_CACHE.$$" && mv -f "$PY_CACHE.$$" "$PY_CACHE"; } 2>/dev/null || rm -f "$PY_CACHE.$$"
    fi
fi

[[ -n "$parsed" ]] || exit 0

{ IFS= read -r CWD; } <<<"$parsed"
CWD="${CWD%$'\r'}"; CHAIN=""; [[ "$CWD" == *$'\x1c' ]] && { CHAIN=1; CWD="${CWD%$'\x1c'}"; }
nl=$'\n'
segments=""; [[ "$parsed" == *"$nl"* ]] && segments="${parsed#*"$nl"}"
[[ -n "$segments" ]] || exit 0

dir="$(to_posix "$CWD")"
DIR_LIT=""; [[ -n "$dir" && -d "$dir" ]] || dir="$PWD"
SESSION_DIR="$dir"

claude_resolve "$dir" || true
skip_if_project_hook "block_commands.sh" "$dir"

# commands.conf rules come first, in file order, and the first match decides: a project can BLOCK what
# the built-in ALLOW lets through (a Rust project may block `cargo publish --dry-run`) or ALLOW a built-in BLOCK.
# `${B}` in a rule stands for the word-boundary prefix above. CRs are dropped (the file may be CRLF).
CONF_KIND=(); CONF_RE=()
CONF="${CLAUDE_DIR:+$CLAUDE_DIR/commands.conf}"
if [[ -n "$CONF" && -f "$CONF" ]]; then
    # A short file, so a here-string: under Git Bash a `< <(...)` can read another process's data.
    conf_lines="$(tr -d '\r' < "$CONF" | grep -vE '^[[:space:]]*(#|$)')"
    while read -r kind re; do
        case "$kind" in
            ALLOW|BLOCK|WARN|ASK) CONF_KIND+=("$kind"); CONF_RE+=("${re//\$\{B\}/$B}") ;;
        esac
    done <<<"$conf_lines"
fi
# Both test every form of the segment in FORMS: as written and, when it runs git, its canonical form.
# An ALLOW rule reads BARE instead, the forms cut at a trailing comment: the split keeps a comment's
# words in the segment, and an allowed command named there would lift every rule on what runs.
conf_rule() {  # conf_rule: sets RULE to the kind of the first commands.conf rule that matches
    local i j f
    RULE=""
    for i in "${!CONF_RE[@]}"; do
        for j in "${!FORMS[@]}"; do
            f="${FORMS[j]}"; [[ "${CONF_KIND[i]}" == ALLOW ]] && f="${BARE[j]}"
            [[ "$f" =~ ${CONF_RE[i]} ]] && { RULE="${CONF_KIND[i]}"; return 0; }
        done
    done
    return 1
}

matches() {  # matches <pattern>...
    local p f
    for p in "$@"; do
        for f in "${FORMS[@]}"; do [[ "$f" =~ $p ]] && return 0; done    # ERE, as grep -E; no process per test
    done
    return 1
}
allowed() { local FORMS=("${BARE[@]}"); matches "${ALLOW[@]}"; }

# abs_path <path>: off Windows to_posix leaves C:\x as C:/x, which joined to a temp cwd would pass as
# a throwaway repo.
abs_path() { [[ "$1" == /* || "$1" == [A-Za-z]:/* ]]; }

# resolve <path> [base]: <path> against <base> (default $dir), a quoted space (\x1e) turned back.
resolve() {
    local path="${1//$'\x1e'/ }"
    case "$path" in
        "~"|"~/"*) path="$HOME${path#\~}" ;;
        '$HOME'*) path="$HOME${path#\$HOME}" ;;
        '${HOME}'*) path="$HOME${path#\$\{HOME\}}" ;;
    esac
    path="$(to_posix "$path")"
    abs_path "$path" && echo "$path" || echo "${2:-$dir}/$path"
}

# built_path <path>: the path is built at run time (a variable, a substitution), so the hook cannot
# know the repo it names; a commit or push there is judged by the session's repo instead.
built_path() { [[ "$1" == *[\$\`]* ]]; }

# guard_conf <repo dir>: loads the project.conf that serves <repo>; sets G_GUARD (BLOCK_MAIN applies)
# and G_WARN (PUSH_WARN there). A repo with no .claude at or above it is unmanaged (no main guard,
# PUSH_WARN's default) whatever the session's project is, so CLAUDE_PROJECT_DIR is not consulted.
declare -A GUARD_CACHE=()
# The payload cwd, resolved above, is cached only when its own walk found the .claude.
if [[ -n "${PROJECT_DIR:-}" && ( "$dir/" == "$PROJECT_DIR/"* || "${CHECKOUT_DIR:-}/" == "$PROJECT_DIR/"* ) ]]; then
    load_conf >/dev/null 2>&1; GUARD_CACHE[$dir]="$MANAGED $BLOCK_MAIN $PUSH_WARN"
fi
guard_conf() {
    G_GUARD="no"; G_WARN="ask"; G_MANAGED="no"
    local managed="" block="" warn="" key="$1"
    if [[ -z "${GUARD_CACHE[$key]:-}" ]]; then
        GUARD_CACHE[$key]="$(
            unset CLAUDE_PROJECT_DIR
            if claude_resolve "$1" >/dev/null 2>&1; then
                load_conf >/dev/null 2>&1
                printf '%s %s %s' "$MANAGED" "$BLOCK_MAIN" "$PUSH_WARN"
            else
                printf 'no yes ask'
            fi)"
    fi
    read -r managed block warn <<<"${GUARD_CACHE[$key]}"
    [[ "$managed" == yes ]] && G_MANAGED="yes"
    [[ "$managed" == yes && "$block" == yes ]] && G_GUARD="yes"
    G_WARN="${warn:-ask}"
}

# code_repo_top <repo dir>: the toplevel of a CODE repo, or fail. Docs repos (toplevel named .claude,
# or holding project.conf) are exempt from the main guard: save/park push them to main by design.
code_repo_top() {
    local top
    top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
    top="$(to_posix "$top")"
    [[ "${top##*/}" == ".claude" || -f "$top/project.conf" ]] && return 1
    echo "$top"
}
current_branch() { git -C "$1" symbolic-ref --short -q HEAD 2>/dev/null; }
# is_main <branch> <repo dir>: <branch> is main, master, or the branch the repo's origin/HEAD names,
# which is the one the skills merge into as main.
is_main() {
    local m
    [[ "$1" == main || "$1" == master ]] && return 0
    [[ -n "$1" ]] && m="$(git -C "$2" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)" || return 1
    [[ "$1" == "${m#origin/}" ]]
}

commit_on_main() {  # commit_on_main <repo dir>
    local gitdir
    code_repo_top "$1" >/dev/null || return 1
    git -C "$1" rev-parse -q --verify HEAD >/dev/null 2>&1 || return 1      # initial commit
    gitdir="$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)"
    [[ -f "$(to_posix "$gitdir")/MERGE_HEAD" ]] && return 1                 # concluding a merge
    is_main "$(current_branch "$1")" "$1"
}
main_guarded() { guard_conf "$1"; [[ "$G_GUARD" == yes ]] && commit_on_main "$1"; }  # main_guarded <dir>: a commit there is blocked

# no_redirs <words...>: sets ARGS to the words that are no part of a redirection or of a trailing
# comment. The split leaves both as words of the segment: `2>&1` arrives as `2`, `>&`, `1`; the plain
# split keeps it one word. A word that opens with # may open a comment, or be a quoted argument ('#'
# and '#x' arrive without their quotes), so UNCUT is set to the words read the other way.
no_redirs() {
    local w=("$@") i a cut=""
    ARGS=(); UNCUT=()
    for (( i = 0; i < ${#w[@]}; i++ )); do
        a="${w[i]}"
        [[ "$a" == '#'* ]] && cut=1
        if [[ "$a" =~ ^[0-9]+$ && "${w[i+1]:-}" =~ ^[\<\>\&] ]]; then continue; fi
        if [[ "$a" =~ ^[\<\>\&][\<\>\&]*$ ]]; then i=$((i + 1)); continue; fi
        [[ "$a" =~ ^[0-9]*[\<\>\&] ]] && continue
        [[ -n "$cut" ]] || ARGS+=("$a")
        UNCUT+=("$a")
    done
}

# switch_target <checkout|switch> <args...>: the branch the segment leaves checked out, or nothing
# when it switches no branch (`checkout <ref> -- <paths>`, `checkout <ref> <path>`).
switch_target() {
    local sub="$1" a new="" skip="" pos=()
    shift
    no_redirs "$@"
    for a in ${ARGS[@]+"${ARGS[@]}"}; do
        if [[ -n "$skip" ]]; then new="$a"; skip=""; continue; fi
        case "$a" in
            --) [[ "$sub" == checkout ]] && return 0; break ;;
            -c|-C|-b|-B|--create|--force-create|--orphan) skip=1 ;;
            --create=*|--force-create=*|--orphan=*) new="${a#*=}" ;;
            -*) ;;
            *) pos+=("$a") ;;
        esac
    done
    if [[ -n "$new" ]]; then echo "$new"; return 0; fi
    [[ ${#pos[@]} -eq 1 ]] || return 0
    a="${pos[0]}"
    [[ "$a" == - ]] && a="$(git -C "$repo" rev-parse --abbrev-ref '@{-1}' 2>/dev/null)"
    echo "$a"
}

# push_to_main <repo dir> <push args...>: does this push update main/master on the remote?
# Explicit refs count wherever they point (`origin main`, `HEAD:main`, `--delete main`); a push with
# no refspec, `HEAD`, `@` or a ref built at run time (`"$(git branch --show-current)"`) is taken to
# push the checked-out branch. `--all`/`--mirror` always include main.
push_to_main() {
    local repo="$1"; shift
    code_repo_top "$repo" >/dev/null || return 1
    local cur a dst positional=() tags_only="no" skip=""
    cur="$(current_branch "$repo")"
    for a in "$@"; do
        if [[ -n "$skip" ]]; then skip=""; continue; fi
        case "$a" in
            --all|--mirror) return 0 ;;
            --tags) tags_only="yes" ;;
            -o|--push-option|--receive-pack|--exec|--repo) skip=1 ;;
            -*) ;;
            *) positional+=("$a") ;;
        esac
    done
    if [[ ${#positional[@]} -le 1 ]]; then
        [[ "$tags_only" == yes ]] && return 1
        is_main "$cur" "$repo"; return
    fi
    for a in "${positional[@]:1}"; do
        a="${a#+}"
        if [[ "$a" == *:* ]]; then dst="${a#*:}"; [[ -n "$dst" ]] || dst="${a%%:*}"; else dst="$a"; fi
        [[ "$dst" == HEAD || "$dst" == @ ]] || built_path "$dst" && dst="$cur"
        dst="${dst#refs/heads/}"
        is_main "$dst" "$repo" && return 0
    done
    return 1
}

git_path() { resolve "$1" "$2"; }  # git_path <path> <base>: <path> as git reads it, relative to <base>

# git_words <words...>: if the segment runs git, sets GIT_SUB, GIT_ARGS and GIT_CDIR, the repo it
# works in, past git's global options (see G above). --work-tree names the checkout; failing that, a
# --git-dir ending in .git sits in it. Both are read relative to -C, as git reads them.
git_words() {
    GIT_SUB=""; GIT_ARGS=(); GIT_CDIR="$dir"
    local w i=0 n=$# gd="" wt=""
    local words=("$@")
    while (( i < n )); do
        w="${words[i]}"
        case "$w" in
            [A-Za-z_]*=*|'{'|'!'|time|command|env|sudo|nohup|exec|do|then|else|elif|if|while|until) i=$((i + 1)); continue ;;
        esac
        break
    done
    w="${words[i]:-}"; w="${w##*[/\\]}"; w="${w,,}"
    [[ "$w" == git || "$w" == git.exe ]] || return 1
    i=$((i + 1))
    while (( i < n )); do
        w="${words[i]}"
        case "$w" in
            -C) i=$((i + 1)); GIT_CDIR="$(git_path "${words[i]:-.}" "$GIT_CDIR")" ;;
            --git-dir=*) gd="${w#*=}" ;;
            --work-tree=*) wt="${w#*=}" ;;
            --git-dir) i=$((i + 1)); gd="${words[i]:-}" ;;
            --work-tree) i=$((i + 1)); wt="${words[i]:-}" ;;
            -c|--namespace|--config-env|--super-prefix|--attr-source) i=$((i + 1)) ;;
            -*) ;;
            *) GIT_SUB="$w"; GIT_ARGS=("${words[@]:i+1}"); break ;;
        esac
        i=$((i + 1))
    done
    [[ -n "$GIT_SUB" ]] || return 1
    if [[ -n "$wt" ]]; then
        GIT_CDIR="$(git_path "$wt" "$GIT_CDIR")"
    elif [[ -n "$gd" ]]; then
        gd="$(git_path "$gd" "$GIT_CDIR")"; gd="${gd%/}"
        [[ "$gd" == */.git ]] && gd="${gd%/.git}"
        GIT_CDIR="$gd"
    fi
    return 0
}

# prefixed_git <words...>: git_words for git behind a prefix word that takes arguments of its own
# (`timeout 60 git push`, `env -u X git commit`), which git_words does not step over. Only a segment
# whose command word is one of GIT_PREFIXES counts, so text that names a commit (`echo git commit`) is
# not judged as one.
GIT_PREFIXES=" timeout nice ionice stdbuf xargs sudo env "
prefixed_git() {
    local ws=("$@") k w seen=""
    for (( k = 0; k < ${#ws[@]}; k++ )); do
        w="${ws[k]##*[/\\]}"; w="${w,,}"; w="${w%.exe}"
        if [[ -z "$seen" ]]; then
            case "${ws[k]}" in
                [A-Za-z_]*=*|'{'|'!'|time|command|nohup|exec|do|then|else|elif|if|while|until) continue ;;
            esac
            [[ "$GIT_PREFIXES" == *" $w "* ]] || return 1
            seen=1
        elif [[ "$w" == git ]]; then
            git_words "${ws[@]:k}"; return
        fi
    done
    return 1
}

# shown <path>: a path for a refusal message. The file tools read Git Bash's /tmp as C:/tmp, so a
# path outside the /<drive>/ form is spelled the Windows way; cygpath only runs on this rare path.
shown() {
    if [[ "$1" == /* && ! "$1" =~ ^/[A-Za-z](/|$) ]] && command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"
    else printf '%s\n' "$1"; fi
}

block() {  # block <segment> <reason>
    echo "BLOCKED: ${1//$'\x1e'/ }" >&2
    echo "$2" >&2
    exit 2
}
block_built() {  # block_built <tool> <segment>
    echo "BLOCKED: the $1 command word is built at run time" >&2
    echo "In: ${2//$'\x1e'/ }. Spell the subcommand as a plain word. If it is reserved for the user, don't find another way to run it; say what you wanted and why." >&2
    exit 2
}

# built_word <words...>: when the segment runs one of BUILT_TOOLS, sets BUILT_TOOL and succeeds if its
# subcommand (the first word that is neither an option nor the value of one) is built at run time.
built_word() {
    local ws=("$@") i=0 w skip=""
    while (( i < ${#ws[@]} )); do
        case "${ws[i]}" in
            [A-Za-z_]*=*|'{'|'!'|time|command|env|sudo|nohup|exec|do|then|else|elif|if|while|until) i=$((i + 1)) ;;
            *) break ;;
        esac
    done
    w="${ws[i]:-}"; w="${w##*[/\\]}"; w="${w,,}"; w="${w%.exe}"; w="${w%.cmd}"
    [[ -n "$w" && " $BUILT_TOOLS " == *" $w "* ]] || return 1
    BUILT_TOOL="$w"
    for w in "${ws[@]:i+1}"; do
        # A substitution as a workspace's value can hold a blank, which the publish rule's option
        # pattern does not step over.
        if [[ "$skip" == ws && ( "$w" == '$' || "$w" == *'$('* || "$w" == *'`'* ) ]]; then return 0; fi
        if [[ -n "$skip" ]]; then skip=""; continue; fi
        case "$w" in
            -R|--repo|--prefix|--manifest-path|-C|--cwd|--dir|--directory|--project) skip=1; continue ;;
            -F|--filter|--workspace) skip=ws; continue ;;
            -w) [[ "$BUILT_TOOL" == npm ]] && skip=ws; continue ;;    # npm's workspace; pnpm's -w takes no value
            -*) continue ;;
        esac
        # shellcheck disable=SC2053
        [[ "$w" == $BUILT_CHARS ]]
        return
    done
    return 1
}

# commit_files <top>: the files the commit in <top> takes: the staged ones, plus those a `git commit -a`
# or an earlier `git add` in the same command will stage, since the hook runs before either does.
commit_files() {
    local top="$1" i w dd a paths opt
    git -C "$top" diff --cached --name-only --diff-filter=d 2>/dev/null
    [[ -n "$commit_all" ]] && git -C "$top" diff --name-only --diff-filter=d 2>/dev/null
    for i in "${!ADD_DIRS[@]}"; do
        [[ "$(code_repo_top "${ADD_DIRS[i]}")" == "$top" ]] || continue
        IFS=$'\x1f' read -r -a a <<<"${ADD_ARGS[i]}"
        paths=(); opt=""; dd=""
        for w in ${a[@]+"${a[@]}"}; do
            if [[ -n "$dd" ]]; then paths+=("$w"); continue; fi
            case "$w" in
                --) dd=1 ;;
                -A|--all|--no-ignore-removal) opt=all ;;
                -u|--update) [[ -n "$opt" ]] || opt=update ;;
                -*) ;;
                *) paths+=("$w") ;;
            esac
        done
        if (( ${#paths[@]} )); then git -C "${ADD_DIRS[i]}" ls-files -m -o --exclude-standard --full-name -- "${paths[@]}" 2>/dev/null
        elif [[ "$opt" == all ]]; then git -C "$top" ls-files -m -o --exclude-standard 2>/dev/null
        elif [[ "$opt" == update ]]; then git -C "$top" ls-files -m 2>/dev/null
        fi
    done
}

# commit_audit: the comment audit's hit lines for the code files of the commit in $commit_repo, under a
# one-line header; nothing when the project is unmanaged, the audit is not installed, or every file is
# clean. Reads at most AUDIT_MAX files, in parallel and each under a time limit, so a commit waits
# a few seconds at most; a file over the limit is named as not audited, after the line cap so it shows.
# AUDIT_SECS leaves room under the hook's 30 s timeout for an audit slowed by other sessions.
AUDIT_MAX=6 AUDIT_LINES=40 AUDIT_SECS="${AUDIT_SECS:-8}"
commit_audit() {
    local cs="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/comment-style" top f i total tmpd l out="" n=0 late=""
    local files=() raw=()
    [[ -f "$cs/audit.sh" && -f "$cs/coverage.sh" ]] || return 0
    guard_conf "$commit_repo"; [[ "$G_MANAGED" == yes ]] || return 0
    top="$(code_repo_top "$commit_repo")" || return 0
    # Through a file: under Git Bash a `< <(...)` can read another process's data, and a list of
    # 64 KiB or more would hang a here-string.
    tmpd="$(mktemp -d 2>/dev/null)" || return 0
    commit_files "$top" >"$tmpd/files"
    mapfile -t raw <"$tmpd/files"
    (( ${#raw[@]} )) || { rm -rf -- "$tmpd"; return 0; }
    claude_resolve "$top" >/dev/null 2>&1 || true
    # shellcheck source=/dev/null
    . "$cs/coverage.sh"
    audit_pick "${CLAUDE_DIR:-}" "$cs/audit.sh"
    declare -A seen=()
    for f in "${raw[@]}"; do
        f="${f%$'\r'}"
        [[ -n "$f" && -z "${seen[$f]:-}" ]] || continue
        seen[$f]=1
        audit_code "$top" "$f" && audit_covers "$f" && files+=("$f")
    done
    total=${#files[@]}
    (( total )) || { rm -rf -- "$tmpd"; return 0; }
    (( total > AUDIT_MAX )) && files=("${files[@]:0:AUDIT_MAX}")
    for i in "${!files[@]}"; do
        (audit_one "$top" "${files[i]}" "$AUDIT_SECS" >"$tmpd/$i"; echo "$?" >"$tmpd/$i.rc") &
    done
    wait
    for i in "${!files[@]}"; do
        if [[ "$(cat "$tmpd/$i.rc" 2>/dev/null)" == 124 ]]; then
            late+="not audited: ${files[i]} (timeout)"$'\n'; continue
        fi
        f=""
        while IFS= read -r l || [[ -n "$l" ]]; do
            [[ "$l" == "  density: "* || "$l" == "  clean: "* || -z "$l" ]] && continue
            [[ -z "$f" ]] && { f=1; out+="${files[i]}"$'\n'; n=$((n + 1)); }
            out+="$l"$'\n'; n=$((n + 1))
        done < "$tmpd/$i"
    done
    rm -rf -- "$tmpd"
    [[ -n "$out$late" ]] || return 0
    if (( n > AUDIT_LINES )); then
        out="$(head -n "$AUDIT_LINES" <<<"$out")"$'\n'"... $((n - AUDIT_LINES)) more lines: bash $cs/run.sh <files>"$'\n'
    fi
    out+="$late"
    l=""; (( total > ${#files[@]} )) && l=" Read the first ${#files[@]} of $total files."
    printf '%s%s\n%s' "COMMENT AUDIT of this commit's code files (comment-style; it does not block): fix each hit in the next commit, or keep it and say why." "$l" "$out"
}

# json_str <text>: <text> as the inside of a JSON string.
json_str() {
    local s="$1"
    s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\t'/\\t}"; s="${s//$'\r'/}"; s="${s//$'\n'/\\n}"
    printf '%s' "${s//[$'\001'-$'\037']/}"
}

# temp_path <word>: succeeds when <word> names something inside a temp area, spelled literally: no other
# variable, no . or .. component, never the temp root itself or a glob for all it holds (/tmp/*).
# $TMPDIR counts only when it is set here.
temp_path() {
    local p="${1//$'\x1e'/ }" t='\$tmpdir|\$\{tmpdir\}|'
    p="${p//\\//}"; p="${p,,}"
    [[ -n "${TMPDIR:-}" ]] || t=""
    [[ "$p" =~ ^(/tmp|${t}\$env:te?mp|([a-z]:|/[a-z])/users/[^/]+/appdata/local/temp)/+([^/].*)$ ]] || return 1
    p="/${BASH_REMATCH[3]}/"
    [[ "$p" =~ ^/[*?.]+/ ]] && return 1
    [[ "$p" != *[\$\`]* && "$p" != */./* && "$p" != */../* ]]
}

# temp_word <word>: temp_path, or a relative path that lands under a temp area from the dir a cd in this
# command reached, trusted only when every cd named a literal place and none could be skipped (CHAIN). A
# word opening with a dot after any ./ is refused, since some shells expand .* to the parent.
temp_word() {
    local p="$1"
    temp_path "$p" && return 0
    [[ -n "$CHAIN" && -n "$DIR_LIT" ]] || return 1
    while [[ "$p" == ./* ]]; do p="${p#./}"; done
    [[ -n "$p" && "$p" != [.~/-]* && "$p" != *[\$\`:\\]* ]] || return 1
    temp_path "$dir/$p"
}

# rm_judge <i> <words...>: succeeds when words[i] is a delete command that recurses into a path not
# under a temp area. rm reads POSIX options on Bash; PowerShell's Remove-Item and its aliases take
# any prefix of -Recurse. An option's value (-Path x) counts as a path, so -Filter and -Include ask.
RM_NAMES=" rm rmdir rd del erase ri remove-item "
rm_judge() {
    local j=$1; shift
    local ws=("$@") n=$# name w l rec="" dd="" paths=() p
    name="${ws[j]:-}"; name="${name##*[/\\]}"; name="${name,,}"; name="${name%.exe}"
    [[ -n "$name" && "$RM_NAMES" == *" $name "* ]] || return 1
    RM_NPATHS=0
    for (( j = j + 1; j < n; j++ )); do
        w="${ws[j]}"
        if [[ "$w" =~ ^[\<\>\&]+$ ]]; then j=$((j + 1)); continue; fi
        [[ "$w" =~ ^[0-9]+$ && "${ws[j+1]:-}" =~ ^[\<\>\&]+$ ]] && continue
        [[ "$w" == ";" || "$w" == "+" ]] && break
        if [[ "$name" != rm && "$w" =~ ^//?[[:alpha:]]$ ]]; then
            [[ "${w,,}" == */s ]] && rec=1
            continue
        fi
        if [[ -z "$dd" && "$w" == -* ]]; then
            l="${w,,}"
            if [[ "$w" == -- ]]; then dd=1
            elif [[ "$name" == rm && "$IS_PS" != yes ]]; then
                [[ "$l" == --recursive || ( "$w" == -[!-]* && "$l" == *r* ) ]] && rec=1
            elif [[ "$l" =~ ^-r(e(c(u(r(s(e)?)?)?)?)?)?(:.*)?$ ]]; then rec=1
            fi
            continue
        fi
        paths+=("$w")
    done
    RM_NPATHS=${#paths[@]}
    [[ -n "$rec" ]] || return 1
    for p in ${paths[@]+"${paths[@]}"}; do temp_word "$p" || return 0; done
    (( ${#paths[@]} == 0 ))
}

# find_judge <i> <words...>: succeeds when words[i] is a find whose -delete reaches a path not under a
# temp area; a find given no path searches the current directory.
find_judge() {
    local j=$(($1 + 1)); shift
    local ws=("$@") n=$# paths=() del="" p stop='[-()!,]*'
    while (( j < n )); do
        case "${ws[j]}" in
            -H|-L|-P|-O*) j=$((j + 1)) ;;
            -D) j=$((j + 2)) ;;
            *) break ;;
        esac
    done
    # shellcheck disable=SC2053
    while (( j < n )) && [[ "${ws[j]}" != $stop ]]; do paths+=("${ws[j]}"); j=$((j + 1)); done
    for (( ; j < n; j++ )); do [[ "${ws[j]}" == -delete ]] && del=1; done
    [[ -n "$del" ]] || return 1
    for p in ${paths[@]+"${paths[@]}"}; do temp_word "$p" || return 0; done
    (( ${#paths[@]} == 0 ))
}

# rm_tree <words...>: succeeds when a word of the segment starts a delete that rm_judge or find_judge
# asks for. Every word counts, since a delete runs behind any prefix (timeout, nice, wsl, xargs, find
# -exec); a quoted phrase is one word, so text that names a delete is not read as one. In a git
# segment only the words after the subcommand count, so `git rm -r` stays git's. A -delete with no
# find in its segment (a `\(` splits one) asks.
rm_tree() {
    local ws=("$@") n=$# s=0 w found="" del=""
    [[ -n "${GIT_SUB:-}" ]] && s=$((n - ${#GIT_ARGS[@]}))
    for (( ; s < n; s++ )); do
        w="${ws[s]##*[/\\]}"; w="${w,,}"; w="${w%.exe}"
        if [[ "$RM_NAMES" == *" $w "* ]]; then rm_judge "$s" "${ws[@]}" && return 0
        elif [[ "$w" == find ]]; then found=1; find_judge "$s" "${ws[@]}" && return 0
        elif [[ "$w" == -delete ]]; then del=1
        fi
    done
    [[ -n "$del" && -z "$found" ]]
}

# A Get-ChildItem -Recurse piped into a delete with no path of its own deletes the listed tree; the
# split drops the pipe, so the segment before counts. Sets LISTED to that segment when it lists a tree
# outside a temp area.
list_tree() {
    local w
    w="${1,,}"; w="${w##*[/\\]}"
    LISTED=""
    [[ " gci ls dir get-childitem " == *" $w "* ]] || return 0
    IS_PS=yes rm_judge 0 remove-item "${@:2}" && LISTED="${*}"
    return 0
}

# scratch_step <words...>: succeeds when the step is bash itself running, by an absolute path, the
# scratch.sh beside this hook's own skills folder, which judges each path where it really is when it
# runs: the step then passes as one an ALLOW rule names. A script of that name anywhere else, or one
# reached through a relative path or another program, is judged as any script is. So is the step when
# an argument holds a substitution or a process substitution, which runs a command of its own.
scratch_step() {
    local w p="${2:-}"
    [[ "$IS_PS" != yes && ( "$1" == bash || "$1" == bash.exe ) && $# -ge 3 ]] || return 1
    p="${p//$'\x1e'/ }"; p="${p//\\//}"
    abs_path "$p" && [[ "${p##*/}" == scratch.sh ]] || return 1
    for w in "${@:3}"; do [[ "$w" != *'$('* && "$w" != *'`'* && "$w" != *[\<\>]'('* ]] || return 1; done
    p="$(to_posix "$p")"
    [[ -f "$p" && "$p" -ef "$(phys_dir "$_here")/../skills/scratch.sh" ]]
}

# restore_staged_only <restore args...>: succeeds when `git restore` touches the index alone.
restore_staged_only() {
    local a c staged="" tree="" skip=""
    for a in "$@"; do
        if [[ -n "$skip" ]]; then skip=""; continue; fi
        case "$a" in
            --) break ;;
            --staged) staged=1 ;;
            --worktree) tree=1 ;;
            --*) ;;
            -?*) c="${a:1}"; c="${c%%s*}"
                 [[ "$c" == *S* ]] && staged=1
                 [[ "$c" == *W* ]] && tree=1
                 [[ "$a" == *s ]] && skip=1 ;;
        esac
    done
    [[ -n "$staged" && -z "$tree" ]]
}

# OLD_DIR is where `cd -` goes, the dir the last cd or popd left; PUSHED holds the dirs popd returns to.
# HAZY is set once a cd, pushd or popd may have run any number of times. A later cd - or popd may then
# stay or go back, so it stays where a commit would be one on main, the reading that blocks.
# FN_DEPTH counts the braces open in a function body, which runs only when the function is called.
# temp_lifts is set once a segment asks only because the guard reads no temp path in it.
ASKED=(); LISTED=""; dir_delete=""; DIR_STACK=(); OLD_DIR=""; PUSHED=(); HAZY=""; parens=""; prev=""; FN_DEPTH=0
temp_lifts=""
FN_NAME=$'^(function )?[^ =$`\x1c]+$'
warned=""; warn_mode="ask"; ADD_DIRS=(); ADD_ARGS=(); declare -A SWITCHED=()
COMMIT_TOPS=(); declare -A COMMIT_REPO=() COMMIT_ALL=()
while IFS= read -r line; do
    line="${line%$'\r'}"     # Python on Windows ends each line but the last with CRLF
    IS_PS=no; [[ "$line" == $'\x1d'* ]] && { IS_PS=yes; line="${line:1}"; }
    IFS=$'\x1f' read -r -a words <<<"$line"
    [[ ${#words[@]} -gt 0 ]] || continue
    seg="${words[*]}"
    [[ -n "${seg// }" ]] || continue
    # The parser's marks around what runs in a shell of its own, where a cd ends with it. That shell
    # starts from the dir, OLD_DIR and PUSHED of the one around it, kept as one word joined by \x1f.
    # An empty pair after one name word (`f()`, `function f()`) is a function's `()`, and a `{` right
    # after it opens the body. After `a=`, `$` or more words it is an empty array or `$()`.
    fn_body=""; [[ "$parens" == pair && "${words[0]}" == '{' ]] && fn_body=1
    [[ "$parens" == open && "$seg" == $'\x1c)' ]] && parens=pair || parens=""
    last="$prev"; prev="$seg"
    if [[ "$seg" == $'\x1c(' ]]; then
        [[ "$last" =~ $FN_NAME ]] && parens=open
        printf -v a '\x1f%s' ${PUSHED[@]+"${PUSHED[@]}"}
        DIR_STACK+=("$dir"$'\x1f'"$OLD_DIR$a"); continue
    fi
    if [[ "$seg" == $'\x1c)' ]]; then
        if (( ${#DIR_STACK[@]} )); then
            IFS=$'\x1f' read -r -a PUSHED <<<"${DIR_STACK[-1]}"; unset 'DIR_STACK[-1]'
            dir="${PUSHED[0]}"; OLD_DIR="${PUSHED[1]:-}"; PUSHED=("${PUSHED[@]:2}")
        fi
        continue
    fi
    # The arguments of a [System.IO.Directory]::Delete call: the split leaves them a segment of their own.
    if [[ -n "$dir_delete" ]]; then
        a="${words[*]}"; p="${a%%,*}"; p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"
        a="${a,,}"
        if [[ "$a" == *,*'$true'* ]] && ! temp_path "$p"; then ASKED+=("deletes a directory tree: $dir_delete($seg)"); fi
        dir_delete=""; continue
    fi
    w="${words[${#words[@]}-1],,}"
    [[ "$w" == '[system.io.directory]::delete' || "$w" == '[io.directory]::delete' ]] && { dir_delete="$seg"; continue; }

    # A cd behind `{`, `!`, `if`, an assignment or another word that runs it once is followed. Behind
    # then, else, elif, do or a loop's condition, or in a function body, it may run never or many times,
    # so it sets HAZY and is followed only into a dir where a commit is blocked, the reading that blocks.
    k=0; hazy=""; in_fn=""
    if [[ "$IS_PS" == no ]]; then
        (( FN_DEPTH )) && [[ "${words[0]}" == '}' ]] && FN_DEPTH=$((FN_DEPTH - 1))
        if [[ -n "$fn_body" ]] || (( FN_DEPTH )); then in_fn=1; hazy=1; fi
        while (( k < ${#words[@]} - 1 )); do
            case "${words[k]}" in
                then|else|elif|do|while|until) hazy=1 ;;
                '{') [[ -n "$in_fn" ]] && FN_DEPTH=$((FN_DEPTH + 1)) ;;
                [A-Za-z_]*=*|'!'|time|command|builtin|if) ;;
                *) break ;;
            esac
            k=$((k + 1))
        done
        [[ -n "$in_fn" && "${words[k]}" == '{' ]] && FN_DEPTH=$((FN_DEPTH + 1))
    fi
    case "${words[k],,}" in
        cd|pushd|sl|set-location|push-location)
            args=("${words[@]:k+1}")
            a="${args[0]:-}"
            [[ "${a,,}" =~ ^-(literal)?path$ ]] && args=("${args[@]:1}")
            while [[ "${args[0]:-}" =~ ^-[LPe@]+$ ]]; do args=("${args[@]:1}"); done
            [[ "${args[0]:-}" == -- ]] && args=("${args[@]:1}")
            was="$dir"; to=""
            [[ ${#args[@]} -ge 1 && "${args[0]}" != "-" ]] && to="$(resolve "${args[0]}")"
            if [[ -n "$hazy" ]]; then
                HAZY=1; DIR_LIT=""
                [[ -n "$to" ]] && ! built_path "$to" && main_guarded "$to" || continue
                dir="$to"
            elif [[ -n "$to" ]]; then
                dir="$to"; DIR_LIT=1
                built_path "$dir" && { dir="$SESSION_DIR"; DIR_LIT=""; }
            elif [[ ${#args[@]} -eq 0 ]]; then dir="$HOME"; DIR_LIT=1
            elif [[ -n "$HAZY" ]] && main_guarded "$dir"; then DIR_LIT=""
            else dir="${OLD_DIR:-$SESSION_DIR}"; DIR_LIT=""; fi
            OLD_DIR="$was"
            [[ "${words[k],,}" == push* ]] && PUSHED+=("$was")
            continue ;;
        popd|pop-location)
            [[ -n "$hazy" ]] && { HAZY=1; DIR_LIT=""; continue; }
            OLD_DIR="$dir"; DIR_LIT=""
            if [[ -n "$HAZY" ]] && main_guarded "$dir"; then :
            elif (( ${#PUSHED[@]} )); then dir="${PUSHED[-1]}"; unset 'PUSHED[-1]'; else dir="$SESSION_DIR"; fi
            continue ;;
    esac

    FORMS=("$seg")
    if git_words "${words[@]}" || prefixed_git "${words[@]}"; then
        # shellcheck disable=SC2053
        [[ "$GIT_SUB" == $BUILT_CHARS ]] && block_built git "$seg"
        FORMS+=("git $GIT_SUB${GIT_ARGS[*]:+ ${GIT_ARGS[*]}}")
        repo="$GIT_CDIR"
        abs_path "$repo" || repo="$(resolve "$repo")"
        built_path "$repo" && repo="$SESSION_DIR"
        if [[ "$GIT_SUB" == checkout || "$GIT_SUB" == switch ]]; then
            t="$(code_repo_top "$repo")" && SWITCHED["$t"]="$(switch_target "$GIT_SUB" ${GIT_ARGS[@]+"${GIT_ARGS[@]}"})"
        elif [[ "$GIT_SUB" == commit ]]; then
            guard_conf "$repo"
            t="$(code_repo_top "$repo")" || t=""
            # A switch earlier in the same call is not checked out yet when the hook runs.
            b=""
            if [[ "$G_GUARD" != yes ]]; then :
            elif commit_on_main "$repo"; then b="$(current_branch "$repo")"
            elif [[ -n "$t" ]] && is_main "${SWITCHED[$t]:-}" "$repo"; then b="${SWITCHED[$t]}"
            fi
            [[ -z "$b" ]] || block "$seg" "$b is checked out in $(shown "$t"). Commit on the task's branch (a worktree or \`git switch -c\`), never on $b."
            # Each repo committed in is audited after the loop, once, with -a if any of its commits has it.
            # -a alone or in a cluster (-am); the letters after one that takes a value are that value.
            if [[ -n "$t" ]]; then
                [[ -n "${COMMIT_REPO[$t]+x}" ]] || { COMMIT_TOPS+=("$t"); COMMIT_REPO[$t]="$repo"; COMMIT_ALL[$t]=""; }
                skip=""
                for a in ${GIT_ARGS[@]+"${GIT_ARGS[@]}"}; do
                    if [[ -n "$skip" ]]; then skip=""; continue; fi
                    [[ "$a" == --all ]] && COMMIT_ALL[$t]=1
                    [[ "$a" == -[!-]* ]] || continue
                    c="${a:1}"; c="${c%%[mFCctS]*}"
                    [[ "$c" == *a* ]] && COMMIT_ALL[$t]=1
                    [[ "${a:1}" =~ ^[^mFCct]*[mFCct]$ ]] && skip=1
                done
            fi
        elif [[ "$GIT_SUB" == add ]]; then
            ADD_DIRS+=("$repo"); printf -v a '%s\x1f' ${GIT_ARGS[@]+"${GIT_ARGS[@]}"}; ADD_ARGS+=("${a%$'\x1f'}")
        fi
    elif built_word "${words[@]}"; then
        block_built "$BUILT_TOOL" "$seg"
    fi

    BARE=()
    for f in "${FORMS[@]}"; do [[ "$f" == '#'* ]] && f=""; BARE+=("${f%% #*}"); done
    conf_rule
    if [[ "$RULE" == BLOCK ]]; then
        block "$seg" "This command is reserved for the user (commands.conf). Don't find another way to run it; say what you wanted and why."
    fi
    listed="$LISTED"; LISTED=""
    if [[ -z "$RULE" || "$RULE" == ASK ]]; then
        [[ -z "$RULE" ]] && { allowed || scratch_step "${words[@]}"; } && { GIT_SUB=""; repo=""; continue; }
        if matches "${BLOCK[@]}"; then
            block "$seg" "This command is reserved for the user. Don't find another way to run it; say what you wanted and why."
        fi
    fi
    # The main guard is structural: a commands.conf ALLOW does not lift it.
    if [[ "${GIT_SUB:-}" == push ]]; then
        guard_conf "$repo"
        no_redirs ${GIT_ARGS[@]+"${GIT_ARGS[@]}"}
        if [[ "$G_GUARD" == yes ]] && { push_to_main "$repo" ${ARGS[@]+"${ARGS[@]}"} || { (( ${#UNCUT[@]} > ${#ARGS[@]} )) && push_to_main "$repo" "${UNCUT[@]}"; }; }; then
            block "$seg" "This push updates main of $(shown "$(code_repo_top "$repo")"). Push the task's branch and merge through a PR (or the project's merge step); main is never pushed from a session."
        fi
    fi
    if [[ "$RULE" == ASK ]]; then
        ASKED+=("a commands.conf ASK rule: $seg")
    elif [[ -z "$RULE" ]]; then
        # A repo under a temp area is throwaway (a test fixture, say), so its git rules do not ask; gh's act
        # on GitHub, and a push on its remote, which is not.
        tmp_repo=""; [[ -n "${GIT_SUB:-}" && "$GIT_SUB" != push ]] && temp_path "$repo" && tmp_repo=1
        if [[ "${GIT_SUB:-}" != restore ]] || ! restore_staged_only ${GIT_ARGS[@]+"${GIT_ARGS[@]}"}; then
            for i in "${!ASK[@]}"; do
                [[ -n "$tmp_repo" && "${ASK[i]}" == "$G"* ]] && continue
                matches "${ASK[i]}" || continue
                ASKED+=("${ASK_WHY[i]}: $seg")
                [[ -n "${GIT_SUB:-}" && "$GIT_SUB" != push && "${ASK[i]}" == "$G"* ]] && temp_lifts=1
                break
            done
        fi
        RM_NPATHS=-1
        if rm_tree "${words[@]}"; then
            ASKED+=("deletes a directory tree: $seg")
        elif [[ -n "$listed" && "$RM_NPATHS" == 0 ]]; then
            ASKED+=("deletes a directory tree: $listed | $seg")
        fi
        list_tree "${words[@]}"
    fi
    if [[ "$RULE" == WARN ]] || { [[ -z "$RULE" ]] && matches "${WARN[@]}"; }; then
        warned="$seg"
        guard_conf "${repo:-$dir}"; warn_mode="$G_WARN"
    fi
    GIT_SUB=""; repo=""
done <<<"$segments"

sys="" ctx="" reason=""
if (( ${#ASKED[@]} )); then
    for a in "${ASKED[@]}"; do reason+="${reason:+\\n}ASK: $(json_str "${a//$'\x1e'/ }")"; done
fi
if [[ -n "$warned" ]]; then
    shown="$(json_str "${warned//$'\x1e'/ }")"
    if [[ "$warn_mode" == notice ]]; then
        sys="NOTICE: $shown - this writes to the remote. Allowed, but only when the user asked for it; otherwise stop and confirm."
        ctx="$sys"
    else
        reason+="${reason:+\\n}Leaves this machine: $shown"
    fi
fi
# Each repo's audit can take AUDIT_SECS, so AUDIT_REPOS of them stay under the hook's 30 s timeout.
AUDIT_REPOS=3
for i in "${!COMMIT_TOPS[@]}"; do
    t="${COMMIT_TOPS[i]}"
    if (( i >= AUDIT_REPOS )); then audit="not audited: $(shown "$t") (over $AUDIT_REPOS repos in one call)"
    else commit_repo="${COMMIT_REPO[$t]}"; commit_all="${COMMIT_ALL[$t]}"; audit="$(commit_audit)"; fi
    [[ -n "$audit" ]] || continue
    (( ${#COMMIT_TOPS[@]} > 1 )) && audit="$(shown "$t"):"$'\n'"$audit"
    ctx="${ctx:+$ctx\\n\\n}$(json_str "$audit")"
done
if [[ -n "$sys$ctx$reason" ]]; then
    out="{"
    [[ -n "$sys" ]] && out+="\"systemMessage\":\"$sys\","
    out+="\"hookSpecificOutput\":{\"hookEventName\":\"PreToolUse\""
    if [[ -n "$reason" && "$DECISION" == deny ]]; then
        fix=""
        if (( ${#ASKED[@]} )) && [[ "${ASKED[*]}" == *"deletes a directory tree: "* ]]; then
            temp_lifts=1
            # A PowerShell delete gets this line too, and a plain bash there starts WSL.
            h="$(scratch_sh)" && fix="With the Bash tool, for a clean folder run \`bash \"$h\" new <scratchpad> <name>\`, and delete in a scratchpad or mktemp folder only with \`bash \"$h\" rm <path>...\`. "
        fi
        [[ -n "$temp_lifts" ]] && fix+="Write a temp path out in full, with no variable from an earlier call."
        agent_hint "$fix"
        reason+="\\n$(json_str "$HINT")"
    fi
    [[ -n "$reason" ]] && out+=",\"permissionDecision\":\"$DECISION\",\"permissionDecisionReason\":\"$reason\""
    [[ -n "$ctx" ]] && out+=",\"additionalContext\":\"$ctx\""
    printf '%s}}\n' "$out"
fi
exit 0
