#!/usr/bin/env bash
# The task branch the plan names, its unmerged commits and the checkout /check runs in;
# done/resolve.sh prints them at step 0.
#
#     bash branch.sh
#
# The branch comes from the plan's `Branch:` line or its `Create branch` task, ticked or not
# (planlib.sh's plan_branch). Prints `branch=<branch> main=<main>` (`branch=none in plan` when the
# plan names none; main is origin/HEAD's branch, else main, else master). With a plan naming none,
# the candidates are the local branches with commits not in <main> and the project checkout's branch
# when it is not <main>: exactly one prints `default: <branch> (<why>)` and is the branch below;
# several or none print `candidates: <branches>` or `candidates: none`. Then, when the branch exists
# locally, `unmerged commits:` and `git log --oneline <main>..<branch>` (no lines: it is merged).
# Last, the checkout /check runs in: `checkout: <dir> (<branch>)`, the one holding a branch with
# unmerged commits, else the project's; or `NO CHECKOUT: ...` with the command that checks it out
# when no checkout holds that branch. It never switches a checkout.
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
P="$PROJECT_DIR"
plan="$CLAUDE_DIR/$WORK_CURRENT/plan.md"
b="$(plan_branch "$plan")"
main="$(repo_main "$P")"
cur="$(git -C "$P" branch --show-current 2>/dev/null)"
echo "branch=${b:-none in plan} main=$main"
if [[ -z "$b" && -f "$plan" ]]; then
  unm="$(git -C "$P" for-each-ref --format='%(refname:short)' refs/heads | while IFS= read -r r; do
    [[ "$r" != "$main" && -n "$(git -C "$P" rev-list -n1 "$main..refs/heads/$r" 2>/dev/null)" ]] && echo "$r"; done)"
  cand="$( { printf '%s\n' "$unm"; [[ -n "$cur" && "$cur" != "$main" ]] && echo "$cur"; } | sed '/^$/d' | sort -u)"
  if [[ -n "$cand" && "$(wc -l <<<"$cand")" -eq 1 ]]; then
    b="$cand" why=()
    [[ "$b" == "$cur" ]] && why+=("checked out in the project")
    [[ "$unm" == "$b" ]] && why+=("the only local branch with commits not in $main")
    echo "default: $b ($(printf '%s\n' "${why[@]}" | paste -sd';' | sed 's/;/; /g'))"
  else
    echo "candidates: $(paste -sd' ' <<<"${cand:-none}")"
  fi
fi
co="$P" cob="${cur:-detached}"
if [[ -n "$b" ]] && git -C "$P" rev-parse --verify --quiet "refs/heads/$b" >/dev/null; then
  echo "unmerged commits:"; git -C "$P" log --oneline "$main..$b"
  if [[ -n "$(git -C "$P" rev-list -n1 "$main..refs/heads/$b")" ]]; then
    co="$(plan_worktree "$P" "$b")" cob="$b"
    [[ -n "$co" ]] || { echo "NO CHECKOUT: no checkout holds $b, so /check cannot run on it; check it out, then run /done again: git -C '$(tool_path "$P")' switch $b"; exit 0; }
  fi
fi
echo "checkout: $(tool_path "$co") ($cob)"
exit 0
