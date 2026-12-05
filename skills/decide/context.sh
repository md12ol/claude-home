#!/usr/bin/env bash
# Prints what /decide reads before asking: the project's local/decide.md, then the decisions that touch the question.
#
#     KEYWORDS='<regex>' bash context.sh      # an extended regex, matched case-insensitively
#
# First `resolve.sh --guard decide`: a family root, a missing .claude, an unknown owner or a per-repo
# root prints its `STOP: ...` (or `NO ENV: ...`) line and the instruction line, and exits 1 with
# nothing read or written. Otherwise prints `docs=<.claude> handoff=<path|none>
# tracker=<cli>[ repo=<owner/repo>|NONE]` (handoff is none when the current task has no
# handoff.md); after `repo=NONE`, resolve.sh's `repo=NONE: no gh call, with -R or without; ...`
# line. Then local/decide.md (under a `--- local/decide.md (wins over this file) ---` line) when
# there is one, followed by `== routing (from local/decide.md)` and either a `routing: none ...` line or one
# `ROUTE: <rule>` line per rule that sends a kind of decision away from decisions.md and a closing
# `ROUTE: apply ...` line. Then, with KEYWORDS, a `--- entries of <path> matching '<KEYWORDS>'`
# line, every dated work/decisions.md entry whose heading or body matches, whole, its heading
# prefixed with its line number as `<n>:`, and `matches: <n> of <m> entries`; without KEYWORDS, the
# last 30 `## ` headings with their line numbers. A missing file prints `no <path> yet: append.sh
# creates it`. Exits 0 past the guard.
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
env_guard decide
h="$CLAUDE_DIR/$WORK_CURRENT/handoff.md"; if [[ -f "$h" ]]; then h="$(tool_path "$h")"; else h=none; fi
r=""; [[ "${TRACKER_CLI:-none}" != gh ]] || r=" repo=${TRACKER_REPO:-NONE}"
echo "docs=$(tool_path "$CLAUDE_DIR") handoff=$h tracker=${TRACKER_CLI:-none}$r"
[[ -z "$env_guard_note" ]] || printf '%s\n' "$env_guard_note"
a="$CLAUDE_DIR/local/decide.md"
if [[ -f "$a" ]]; then
    echo "--- local/decide.md (wins over this file) ---"; cat "$a"
    # A routing rule is a list item, wrapped lines joined, that sends a decision past decisions.md.
    rules="$(tr -d '\r' <"$a" | awk '
        function flush() { if (item != "") print item; item = "" }
        /^ *([-*]|[0-9]+\.) / { flush(); item = $(0); next }
        /^ +[^ ]/ && item != "" { sub(/^ +/, " "); item = item $(0); next }
        { flush() }
        END { flush() }' |
        grep -iE '(not|instead of|rather than) (a |an |the |in )?`?decisions\.md|not decidable' |
        sed -E 's/^ *([-*]|[0-9]+\.) +//; s/\*\*//g')"
    echo "== routing (from local/decide.md)"
    if [[ -z "$rules" ]]; then echo "routing: none matched the routing phrases; a rule worded otherwise in the addendum above still applies"; else
        while IFS= read -r l; do echo "ROUTE: $l"; done <<<"$rules"
        echo "ROUTE: apply each rule above, before any question or append.sh, to every thread that touches another owner's practice, a shared file or anything the rule names; never judge a rule away; when unsure, route it and say \"routed by local/decide.md: <rule>\". A routed thread is written where the rule says and gets no decisions.md entry"
    fi
fi
f="$CLAUDE_DIR/work/decisions.md"
if [[ ! -f "$f" ]]; then echo "no $(tool_path "$f") yet: append.sh creates it"
elif [[ -z "${KEYWORDS:-}" ]]; then grep -n '^## ' "$f" | tail -n 30
else
    echo "--- entries of $(tool_path "$f") matching '$KEYWORDS'"
    # One entry per line, its lines joined by \036, so grep -i matches case-insensitively without
    # lowercasing the regex (which would turn \S into \s). Through a file: the 64 KiB here-string hang.
    one="$(mktemp)"
    tr -d '\r' <"$f" | awk '
        function flush() { if (buf != "") print buf; buf = "" }
        /^## / { flush(); if ($(0) !~ /^## [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) { on = 0; next } on = 1; buf = NR ":" $(0); next }
        on { buf = buf "\036" $(0) }
        END { flush() }' >"$one"
    m="$(grep -c . "$one")"
    hits="$(grep -iE -- "$KEYWORDS" "$one" 2>&1)"; rc=$?
    if ((rc == 2)); then echo "KEYWORDS: bad regex: $hits"
    else
        [[ -z "$hits" ]] || printf '%s\n' "$hits" | tr '\036' '\n'
        echo "matches: $(grep -c . <<<"$hits") of ${m:-0} entries"
    fi
    rm -f "$one"
fi
exit 0
