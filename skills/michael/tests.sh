#!/usr/bin/env bash
# Tests for michael/repo.sh's visibility line and michael/session.sh's config session. Run through
# skills/test.sh.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
cs() { HOME="$TMP/home" CLAUDE_CONFIG_DIR="$1" bash "$ROOT_DIR/skills/michael/session.sh" 2>&1; echo "rc=$?"; }
mkdir -p "$TMP/home" "$TMP/cfg/rules" "$TMP/other/rules"
printf '# Config session\r\nnote: session: not this\r\nsession: Some Session  \r\nsession: Second\r\n' > "$TMP/cfg/rules/config-session.md"
printf 'desk: somewhere\n' > "$TMP/other/rules/config-session.md"
# guards: a CR or trailing blank kept in the name, so the send goes to a session that does not
# exist (platform: a rule file saved with CRLF on Windows); a `session:` inside another line or a
# second one taken instead of the first (contract: michael/SKILL.md step 4 sends to the printed
# name). Its own run: no other fixture runs this script.
check "session: the first session line of a CRLF rule file, trimmed" "session: Some Session|rc=0" "$(cs "$TMP/cfg" | paste -sd'|')"
# guards: no rule file, or one with no session line, printing a name or exit 0, so the skill sends
# to nobody instead of stopping at the link (contract: michael/SKILL.md step 4 stops on NO SESSION:).
# One run per fixture state.
check "session: none with no rule file and with no session line" \
    "NO SESSION: no 'session: <name>' line in $TT/none/rules/config-session.md|rc=1|NO SESSION: no 'session: <name>' line in $TT/other/rules/config-session.md|rc=1" \
    "$(cs "$TMP/none" | paste -sd'|')|$(cs "$TMP/other" | paste -sd'|')"

# A fake gh answering `repo view` with $FAKE_VIS, or failing when it is empty.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/gh" <<'EOF'
#!/bin/sh
[ -n "$FAKE_VIS" ] || { echo "HTTP 404" >&2; exit 1; }
printf '%s\r\n' "$FAKE_VIS"
EOF
chmod +x "$TMP/bin/gh"
repo "$TMP/conf" >/dev/null && git -C "$TMP/conf" remote add origin git@github.com:acme/conf.git
rv() { [[ -z "${2:-}" ]] || git -C "$TMP/conf" remote set-url origin "$2"; (cd "$TMP" && env HOME="$TMP/home" CLAUDE_CONFIG_DIR="$TMP/none" CLAUDE_REPO="$TMP/conf" PATH="$TMP/bin:$PATH" FAKE_VIS="$1" SEARCH='' bash "$ROOT_DIR/skills/michael/repo.sh" 2>&1 | sed -n '1s/ dir=.*//p;2p' | paste -sd' '); }
# guards: a public or unreadable config repo read as private, so the draft carries the reporter's
# project names and commands into a public issue (safety; contract: michael/SKILL.md step 2 branches
# on visibility=), or a gh failure turned into a STOP; a CR from gh kept in the answer (platform:
# Windows gh); an ssh:// or trailing-slash GitHub origin stopped as no GitHub origin (contract:
# michael/SKILL.md step 1 takes the repo from the repo= line). One run per gh answer, each on
# another form of the origin.
check "repo: visibility from gh, unknown when gh fails; the scp, ssh:// and trailing-slash origins named" \
    "repo=acme/conf visibility=public|repo=acme/conf visibility=private|repo=acme/conf visibility=unknown" \
    "$(rv PUBLIC)|$(rv PRIVATE ssh://git@github.com/acme/conf.git)|$(rv '' https://github.com/acme/conf/)"
summary
