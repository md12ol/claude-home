#!/usr/bin/env bash
# Tests for spec/commit.sh: what it stages, and its refusal outside a project. Run through skills/test.sh.
. "$(dirname "${BASH_SOURCE[0]}")/../test-lib.sh"
sp() { local d="$1"; shift; (cd "$d" && env CLAUDE_CONFIG_DIR="$ROOT_DIR" bash "$ROOT_DIR/skills/spec/commit.sh" "$@" 2>&1); }

proj "$TMP/p" 'PEOPLE=solo' 'TRACKER_CLI=none'
D="$TMP/p/.claude"
printf '# Spec: p\n' > "$D/spec.md"; printf '# Decisions\n' > "$D/work/decisions.md"
mkdir -p "$D/work/issues"; printf '# 1 x\n' > "$D/work/issues/1-x.md"; printf 'other\n' > "$D/work/notes.md"
out="$(sp "$TMP/p" 'R1, the first requirement')"
# guards: a broader `git add` commits unrelated docs, or the commit lands in the code repo (safety)
check "commit: the three paths only, in the docs repo, with the line as subject" \
    "1|Spec: R1, the first requirement|spec.md work/decisions.md work/issues/1-x.md|?? work/notes.md|1" \
    "$(has '^committed [0-9a-f]+ Spec: R1, the first requirement$' "$out")|$(git -C "$D" log -1 --format=%s)|$(git -C "$D" show --name-only --format= HEAD | sort | paste -sd' ' -)|$(git -C "$D" status --short)|$(git -C "$TMP/p" rev-list --count HEAD)"
git -C "$D" add work/notes.md; printf 'R2\n' >> "$D/spec.md"; head="$(git -C "$D" rev-parse HEAD)"
out="$(sp "$TMP/p" 'R2')"
# guards: a file someone else staged in the docs repo joins the Spec: commit (safety)
check "commit: another staged file stops it, nothing committed" "STOP: already staged in $TT/p/.claude: work/notes.md; commit or unstage it first|same| M spec.md" "$out|$([[ "$(git -C "$D" rev-parse HEAD)" == "$head" ]] && echo same || echo moved)|$(git -C "$D" status --short spec.md)"
mkdir -p "$TMP/bare"
# $TMP/p's last use: with its docs repo gone, its .claude sits inside the code repo.
rm -rf "$D/.git"; n0="$(git -C "$TMP/p" rev-list --count HEAD)"
# guards: the STOP line is lost, so the session goes on writing outside a project (contract: spec/SKILL.md ends the turn on STOP:);
# or a .claude inside the code repo gets the spec committed into the code history (safety)
check "commit: outside a project; a .claude the code repo holds" "STOP: no .claude/ above $TMP/bare|STOP: $TT/p/.claude is not its own repo|$n0" \
    "$(sp "$TMP/bare" 'x')|$(sp "$TMP/p" 'x' | sed 's/ (it is inside.*//')|$(git -C "$TMP/p" rev-list --count HEAD)"
summary
