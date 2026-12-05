#!/usr/bin/env bash
# Step 7 of /done: moves every file of $WORK_CURRENT into the archive directory, then writes the
# `Task complete` marker to work/decisions.md.
#
#     SLUG='<slug>' bash archive.sh
#
# The move prints `ARCHIVED to <dir>`, or `ARCHIVE FAILED: ...` and exits 1, writing no marker and
# closing no issue. The marker is a heading in the form of the file's newest `Task complete` heading (its slug and
# date replaced, an em dash or middle dot written as ` - `), else `## Task complete: <slug>, <date>`;
# it and its body line, `Closed <date>; archived to \`<dir>/\`.`, are appended with the file's own
# line ending and printed as `MARKER: <heading>` and `MARKER BODY: <line>`, so no session writes
# the body by hand; a decisions.md already holding that body line gets no second marker, only
# `MARKER: already in work/decisions.md, not written again`. The directory is
# work/archive/<YYYY-MM>_<slug> under $CLAUDE_DIR; a slug that carries its own year-month
# (2026-07_api) is the directory name as given. Moves everything, dotfiles included. With
# TRACKER_CLI=none, after the marker, it closes the issue the plan heading
# opens with (`# Plan: #<n> ...`, planlib.sh's plan_issue; file work/issues/<n>-*.md): `Status:
# open` becomes `Status: closed <date>`, the line `- <date>: Archived to <dir>` is appended, and it
# prints `CLOSED: <file>`, or `LOGGED: <file> (already closed)` when the merge closed it, or
# `NO ISSUE FILE: <reason>`. Prints
# `TAKEN: <dir> exists; slug=<slug>-<n>` (the first free <n> from 2, as slug.sh names it) and exits 1
# when the directory exists, `EMPTY: <current>; nothing to archive` and exits 1 when $WORK_CURRENT
# has no files, `BAD SLUG: ...` and exits 1 for a slug planlib's slug_ok refuses; none writes the marker.
set -uo pipefail
[[ -n "${SLUG:-}" ]] || { echo "usage: SLUG=\"<slug>\" bash archive.sh" >&2; exit 2; }
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
[[ -n "${WORK_CURRENT:-}" ]] || { echo "STOP: no task directory here; run step 0 and do what it says"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
slug_ok "$SLUG" || { echo "BAD SLUG: $SLUG is not one directory name ([A-Za-z0-9][A-Za-z0-9._-]*)"; exit 1; }
# slug.sh's dir() names the same directory, so step 1 finds a taken one before anything is written.
dir() { if [[ "$1" =~ ^[0-9]{4}-[0-9]{2}_ ]]; then echo "work/archive/$1"; else echo "work/archive/$(date +%Y-%m)_$1"; fi; }
a="$(dir "$SLUG")"
cd "$CLAUDE_DIR" || exit 1
if [[ -e "$a" ]]; then
    n=2; while [[ -e "$(dir "$SLUG-$n")" ]]; do n=$((n + 1)); done
    echo "TAKEN: $a exists; slug=$SLUG-$n"; exit 1
fi
shopt -s nullglob dotglob
files=("$WORK_CURRENT"/*)
[[ ${#files[@]} -gt 0 ]] || { echo "EMPTY: $WORK_CURRENT; nothing to archive"; exit 1; }
# The move goes first: a marker or a closed issue written before a failed move would be written
# again by the rerun.
if ! { mkdir -p "$a" && mv "${files[@]}" "$a"/; }; then
    echo "ARCHIVE FAILED: $WORK_CURRENT to $a; no marker written, no issue closed; check both"; exit 1
fi
echo "ARCHIVED to $a"

dec=work/decisions.md; today="$(date +%Y-%m-%d)"; eol=$'\n'
[[ -f "$dec" ]] || printf '# Decisions\n' > "$dec"
[[ $(tr -cd '\r' < "$dec" | wc -c) -gt 0 ]] && eol=$'\r\n'
prev="$(tr -d '\r' < "$dec" | grep -E '^## .*Task complete: ' | tail -n1)"
if [[ -n "$prev" ]]; then
    heading="$(printf '%s\n' "$prev" | LC_ALL=C sed -E \
        -e "s/(Task complete: )[^, ]+/\\1$SLUG/" \
        -e "s/[0-9]{4}-[0-9]{2}-[0-9]{2}/$today/g" \
        -e "s/ [^ -~]+ / - /g")"
else
    heading="## Task complete: $SLUG, $today"
fi
body="Closed $today; archived to \`$a/\`."
# The body names the archive directory, so it is this task's marker and no other's.
# grep -c reads to the end: a grep -q exit would fail the pipeline under pipefail by tr's SIGPIPE.
if [[ "$(tr -d '\r' < "$dec" | grep -cxF -- "$body")" != 0 ]]; then
    echo "MARKER: already in $dec, not written again"
else
    [[ "$(tail -c1 "$dec" | od -An -c | tr -d ' ')" == '\n' ]] || printf '%s' "$eol" >> "$dec"
    printf '%s%s%s%s%s' "$eol" "$heading" "$eol" "$body" "$eol" >> "$dec"
    echo "MARKER: $heading"
    echo "MARKER BODY: $body"
fi

if [[ "$TRACKER_CLI" == none ]]; then
    issue="$(plan_issue_file "$CLAUDE_DIR" "$a/plan.md")"
    if [[ -z "$issue" ]]; then echo "NO ISSUE FILE: the plan heading names no #<n> with a work/issues/<n>-*.md"
    elif [[ "$(tr -d '\r' < "$issue" | grep -cE '^Status: *closed')" != 0 ]]; then
        issue_log "$issue" "- $today: Archived to $a"; echo "LOGGED: $issue (already closed)"
    else
        issue_log "$issue" "- $today: Archived to $a" "$today"; echo "CLOSED: $issue"
    fi
fi
exit 0
