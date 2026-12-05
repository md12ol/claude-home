# shellcheck shell=bash
# Sourced by read.sh, and by orchestrate/plan.sh where it exists, after they source env-lib.sh; defines `blockers`.
#
#     blockers <n>      # one `#<m>` (or `<owner/repo>#<m>`) line per open issue that <n> waits on
#
# Two sources: GitHub's native blocked-by (gh's `blockedBy` field, else the REST dependencies
# endpoint, open issues only) and the text form, an issue line saying `Depends on #m` or
# `Blocked by #m` whose #m is still open (TRACKER_CLI=none: work/issues/<m>-*.md has
# `Status: open`; with no file for <m> it prints `#<m> (no issue file)`). When neither native
# source can be read it prints `native blocked-by unread (<gh's error>)`, which callers treat as a
# blocker. Prints nothing when it cannot read the issue.
blockers() {
    local n="$1" out body="" native="" m f seen=" "
    if [[ "${TRACKER_CLI:-none}" == gh ]]; then
        [[ -n "${TRACKER_REPO:-}" ]] && command -v gh >/dev/null 2>&1 || return 0
        # A gh that predates the blockedBy field rejects the whole call; the REST endpoint then
        # gives the same edges. Falling back to the body's text form alone would report a natively
        # blocked issue as clear, so an unread native source is printed as a blocker instead.
        if out="$(gh issue view "$n" -R "$TRACKER_REPO" --json body,blockedBy -q '"native:" + ([.blockedBy.nodes[] | select(.state == "OPEN") | .url] | join(" ")) + "\n" + .body' 2>/dev/null)"; then
            native="$(head -1 <<<"$out" | tr -d '\r')"; native="${native#native:}"; body="$(tail -n +2 <<<"$out" | tr -d '\r')"
        else
            body="$(gh issue view "$n" -R "$TRACKER_REPO" --json body -q .body 2>/dev/null | tr -d '\r')" || return 0
            if ! native="$(gh api "repos/$TRACKER_REPO/issues/$n/dependencies/blocked_by" -q '[.[] | select(.state == "open") | .html_url] | join(" ")' 2>&1)"; then
                echo "native blocked-by unread ($(head -1 <<<"$native" | tr -d '\r'))"
                native=""
            fi
            native="$(tr -d '\r' <<<"$native")"
        fi
        for m in $native; do
            m="$(sed -E 's#^https://github.com/([^/]+/[^/]+)/issues/([0-9]+)$#\1\#\2#' <<<"$m")"
            [[ "${m%#*}" == "$TRACKER_REPO" ]] && m="#${m##*#}"
            echo "$m"; seen="$seen$m "
        done
    else
        f=("$CLAUDE_DIR"/work/issues/"$n"-*.md)
        [[ -f "${f[0]}" ]] || return 0
        body="$(tr -d '\r' < "${f[0]}")"
    fi
    for m in $(grep -iE 'depends on|blocked[ -]by' <<<"$body" | grep -oE '#[0-9]+' | awk '!s[$0]++'); do
        [[ "$m" == "#$n" || "$seen" == *" $m "* ]] && continue
        if [[ "${TRACKER_CLI:-none}" == gh ]]; then
            [[ "$(gh issue view "${m#\#}" -R "$TRACKER_REPO" --json state -q .state 2>/dev/null | tr -d '\r')" == OPEN ]] && echo "$m"
        else
            f=("$CLAUDE_DIR"/work/issues/"${m#\#}"-*.md)
            if [[ ! -f "${f[0]}" ]]; then echo "$m (no issue file)"
            elif grep -q '^Status: open' "${f[0]}"; then echo "$m"; fi
        fi
    done
    return 0
}
