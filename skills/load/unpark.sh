#!/usr/bin/env bash
# Unparks $WORK_PARKED/$SLUG into $WORK_CURRENT, dotfiles included, and takes the park stamp off its
# handoff.md: the `Blocked on:` paragraph goes and the first `**Machine:**` line's ` parked ` turns
# back to ` saved `, line endings kept. Prints `UNPARKED, committed` when the docs repo tracked the
# parked task (the commit takes only the moved paths), then `pushed` when MACHINES=multi, the docs
# repo has an origin, is on its main branch and the push succeeded, else `not pushed: <why>`
# (`MACHINES=single`, `no origin`, `on <branch>, not <main>`, or git's first error line); else
# `UNPARKED, not committed: the docs are tracked by the code repo` when .claude is no repo of its
# own, or `UNPARKED, untracked: not committed`.
# Last, when the parked handoff had one, `was blocked on: <the Blocked on: paragraph, joined>`.
# Exits 1 after a `STOP:` line (no such parked task, a plan.md already in $WORK_CURRENT, any other
# file there without LEFTOVERS=park, no work directory) or `UNPARK FAILED: <slug>: <step> failed;
# ...`, which says whether the rollback left the task parked as before. With LEFTOVERS=park, files in
# $WORK_CURRENT with no plan.md first move to $WORK_PARKED/leftovers-<date>[-<n>], printed as
# `leftovers parked: <dir>`, and go into the unpark commit.
#
#     SLUG=<slug> [LEFTOVERS=park] bash "${CLAUDE_SKILL_DIR}/unpark.sh"      # from the project
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"; s="${SLUG:?usage: SLUG=<slug> bash unpark.sh}"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
[[ -n "${WORK_CURRENT:-}" ]] || { if [[ "${PEOPLE:-}" == shared && -z "${OWNER_DIR:-}" ]]; then echo "STOP: git user.email '${GIT_EMAIL:-}' is not in work/owners.txt"; else echo "STOP: cd into one of: ${SUB_REPOS:-}"; fi; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
cd "$CLAUDE_DIR" || exit 1
slug_ok "$s" && [[ -d "$WORK_PARKED/$s" ]] || { echo "STOP: no parked task '$s'; parked: $(ls "$WORK_PARKED" 2>/dev/null | paste -sd ' ' -)"; exit 1; }
[[ ! -f "$WORK_CURRENT/plan.md" ]] || { echo "STOP: $WORK_CURRENT holds a plan.md; /park that task first"; exit 1; }
shopt -s dotglob nullglob
# The move below overwrites a file of the same name, and an untracked one has no copy anywhere.
left=("$WORK_CURRENT"/*) lo=""
if ((${#left[@]})); then
    [[ "${LEFTOVERS:-}" == park ]] || { echo "STOP: $WORK_CURRENT holds $(printf '%s\n' "${left[@]##*/}" | paste -sd ' ' -) and no plan.md; list them and ask what to do with them, then unpark, or rerun with LEFTOVERS=park to move them to $WORK_PARKED/leftovers-<date>"; exit 1; }
    lo="leftovers-$(date +%F)" n=1
    while [[ -e "$WORK_PARKED/$lo" ]]; do n=$((n + 1)); lo="leftovers-$(date +%F)-$n"; done
    mkdir -p "$WORK_PARKED/$lo" && mv "${left[@]}" "$WORK_PARKED/$lo"/ || { echo "UNPARK FAILED: $s: the leftovers in $WORK_CURRENT could not move to $WORK_PARKED/$lo"; exit 1; }
    echo "leftovers parked: $WORK_PARKED/$lo"
fi
unstamp() {
    local h="$WORK_CURRENT/handoff.md" eol=$'\n' tmp rc
    [[ -f "$h" ]] || return 0
    [[ $(tr -cd '\r' < "$h" | wc -c) -gt 0 ]] && eol=$'\r\n'
    tmp="$(mktemp)" || return 1
    # The paragraph's end is the one task.sh reads; the blank line after it goes too when the line
    # before it was blank, so no double gap is left behind. The result goes back through cat: a mv
    # would give the handoff the temp file's owner-only mode and replace a symlink.
    awk -v eol="$eol" '
        { sub(/\r$/, "") }
        /^(\*\*)?Blocked on:/ { p = 1; next }
        p && !(/^$/ || /^\*\*/ || /^#/ || /^- /) { next }
        p { p = 0; if ($0 == "" && blank) next }
        !m && /^\*\*Machine:\*\*/ { m = 1; sub(/ parked /, " saved ") }
        { printf "%s%s", $0, eol; blank = ($0 == "") }' "$h" > "$tmp" && cat "$tmp" > "$h"
    rc=$?; rm -f "$tmp"; return "$rc"
}
# The same condition as read.sh's pull: a push from an unpulled tree skips the pull-first protection.
push() {
    if [[ "${MACHINES:-single}" == multi ]] || ! git remote get-url --push origin >/dev/null 2>&1; then push_docs_main .
    else echo "not pushed: MACHINES=single"; fi
}
# The unstamp removes the blocker from the handoff, so the report's only source for whether it
# still holds is this line, read before the move.
was="$(blocked_on "$WORK_PARKED/$s/handoff.md")"
blocked() { [[ -z "$was" ]] || echo "was blocked on: $was"; }
mkdir -p "$WORK_CURRENT" || exit 1
names=("$WORK_PARKED/$s"/*); names=("${names[@]##*/}")
bak="$(mktemp)" || exit 1
cp "$WORK_PARKED/$s/handoff.md" "$bak" 2>/dev/null || : > "$bak"
# Puts every moved file back as it was, so a failed step leaves the task parked, not half-moved.
rollback() {
    local n ok=1
    [[ "$1" != git ]] || git reset -q -- "$WORK_PARKED/$s" "$WORK_CURRENT" ${lo:+"$WORK_PARKED/$lo"} 2>/dev/null
    mkdir -p "$WORK_PARKED/$s" || ok=0
    for n in "${names[@]}"; do
        [[ ! -e "$WORK_CURRENT/$n" ]] || mv "$WORK_CURRENT/$n" "$WORK_PARKED/$s/" || ok=0
    done
    [[ ! -s "$bak" ]] || cp "$bak" "$WORK_PARKED/$s/handoff.md" || ok=0
    if [[ -n "$lo" ]]; then mv "$WORK_PARKED/$lo"/* "$WORK_CURRENT"/ && rmdir "$WORK_PARKED/$lo" || ok=0; fi
    ((ok))
}
fail() {
    if rollback "$2"; then echo "UNPARK FAILED: $s: $1 failed; rolled back, so $s is parked as before"
    else echo "UNPARK FAILED: $s: $1 failed, and the rollback did not finish: check $WORK_PARKED/$s and $WORK_CURRENT with git status before anything else"; fi
    rm -f "$bak"; exit 1
}
if [[ -e .git ]] && git ls-files --error-unmatch "$WORK_PARKED/$s" >/dev/null 2>&1; then
    # A plain move, staged after it: git mv refuses a source it does not track, and the parked
    # folder holds one for every file of the task the docs repo ignores.
    mv "$WORK_PARKED/$s"/* "$WORK_CURRENT"/ || fail "the move" git
    rmdir "$WORK_PARKED/$s" || fail "removing $WORK_PARKED/$s" git
    unstamp || fail "the unstamp" git
    # One add per path: git stages nothing when any pathspec of a call matches no file. A path with
    # nothing tracked or staged under it would fail the commit's pathspec, so it is left out; the
    # parked folder's deletions are always staged, so the list is never empty.
    only=()
    for p in "$WORK_PARKED/$s" "$WORK_CURRENT" ${lo:+"$WORK_PARKED/$lo"}; do
        git add -A -- "$p" || fail "staging $p" git
        [[ -z "$(git diff --cached --name-only -- "$p")" ]] || only+=("$p")
    done
    err="$(git commit -q -m "Unpark $s" -- "${only[@]}" 2>&1)" ||
        fail "the commit ($(tr -d '\r' <<<"$err" | grep -v '^[[:space:]]*$' | tail -1))" git
    rm -f "$bak"; echo "UNPARKED, committed"; push; blocked; exit 0
fi
how="untracked: not committed"
[[ -e .git ]] || ! git ls-files --error-unmatch "$WORK_PARKED/$s" >/dev/null 2>&1 ||
    how="not committed: the docs are tracked by the code repo"
mv "$WORK_PARKED/$s"/* "$WORK_CURRENT"/ || fail "the move" plain
rmdir "$WORK_PARKED/$s" || fail "removing $WORK_PARKED/$s" plain
unstamp || fail "the unstamp" plain
rm -f "$bak"; echo "UNPARKED, $how"; blocked; exit 0
