#!/usr/bin/env bash
# Step 4 of /done, after a fix commit: whether `Skill check` runs again, from the files changed since
# the commit the last /check ran on.
#
#     SINCE='<the commit the last /check ran on>' B='<the task branch>' CHECK='<the gate's /check: line>' bash recheck.sh
#
# SINCE is the id of check/run.sh's last `== checked commit:` line. Compares it with the task branch
# B (else the plan's), or the code checkout's HEAD when no such branch exists. A changed file outside
# `.claude/` that is not `*.md`, or is a SKILL.md or CLAUDE.md, prints `recheck: yes (<n> files
# outside .claude/ not Markdown: <files>)`; the rerun's own `== checked commit:` is then the next SINCE. Only such files prints `recheck: no (docs only: <n> files since <SINCE>)` and the CHECK line with
# ` (unchanged by the fix: docs only)` appended; no change prints `recheck: no (no change since
# <SINCE>)` and the CHECK line as given. A SINCE that is no commit prints `recheck: yes (<SINCE> is
# no commit in <repo>)`.
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
since="${SINCE:-}" chk="${CHECK:-}"
[[ -n "$since" && -n "$chk" ]] || { echo "usage: SINCE='<commit>' CHECK='<the gate's /check: line>' bash recheck.sh"; exit 1; }

b="${B:-$(plan_branch "$CLAUDE_DIR/$WORK_CURRENT/plan.md")}"
to=HEAD
[[ -n "$b" ]] && git -C "$PROJECT_DIR" rev-parse --verify --quiet "refs/heads/$b" >/dev/null && to="refs/heads/$b"
if ! git -C "$PROJECT_DIR" rev-parse --verify --quiet "$since^{commit}" >/dev/null; then
    echo "recheck: yes ($since is no commit in $(tool_path "$PROJECT_DIR"))"
    exit 0
fi
# --no-renames lists a rename's old path too, so code renamed to Markdown still counts as code.
changed="$(git -C "$PROJECT_DIR" diff --no-renames --name-only "$since" "$to" --)"
# A SKILL.md or CLAUDE.md is instructions Claude follows, so it is behaviour, not docs.
code="$(awk 'NF && !/^\.claude\// && (!/\.md$/ || /(^|\/)(SKILL|CLAUDE)\.md$/)' <<<"$changed")"
if [[ -n "$code" ]]; then
    echo "recheck: yes ($(wc -l <<<"$code" | tr -d ' ') files outside .claude/ not Markdown: $(paste -sd' ' <<<"$code"))"
elif [[ -n "$changed" ]]; then
    echo "recheck: no (docs only: $(wc -l <<<"$changed" | tr -d ' ') files since $since)"
    echo "$chk (unchanged by the fix: docs only)"
else
    echo "recheck: no (no change since $since)"
    echo "$chk"
fi
exit 0
