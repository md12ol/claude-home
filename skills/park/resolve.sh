#!/usr/bin/env bash
# Step 0 of /park: skills/resolve.sh's output, then what step 1 checks, so step 1 reads nothing by
# hand.
#
#     SLUG='<the slug the user named, or empty>' BLOCKED_LINE='<the blocker as the user gave it, or empty>' bash "${CLAUDE_SKILL_DIR}/resolve.sh"
#
# Prints resolve.sh's output and stops there unless its first line is `docs=...`. Then `plan: <the
# heading line>` or `NO PLAN: <current>/plan.md`; with a plan, `slug=<SLUG> from=argument`, else
# `slug=<slug> from=branch|heading` (planlib.sh's plan_slug, done's rule), then `BAD SLUG: '<slug>';
# ...` for a slug load/unpark.sh would not accept, else `free: <parked>/<slug>` or `TAKEN: <parked>/<slug>`
# followed by that task's heading and `**Blocked on:**` line, indented, and `free: <parked>/<slug>-<n>`,
# the first free name; then `blocker: <text>` from BLOCKED_LINE (else the arguments) or `blocker:
# none given`, and `NOT AN EVENT: ...` after a blocker that names nothing that would unblock it;
# then `== <dir> (<branch>)` and `git status --short` for the code checkout and for the docs repo.
here="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=../env-lib.sh
env_soft=1 . "$here/../env-lib.sh"
verdict="$(env_run "$here/../resolve.sh" park)"
printf '%s\n' "$verdict"
[[ "$verdict" == docs=* ]] || exit 0
set -uo pipefail
# shellcheck source=../save/planlib.sh
. "$here/../save/planlib.sh"
plan="$CLAUDE_DIR/$WORK_CURRENT/plan.md"
if [[ ! -f "$plan" ]]; then echo "NO PLAN: $WORK_CURRENT/plan.md"
else
  echo "plan: $(head -n1 "$plan" | tr -d '\r')"
  if [[ -n "${SLUG:-}" ]]; then line="$SLUG from=argument"; else line="$(plan_slug "$plan")"; fi
  slug="${line% from=*}"
  echo "slug=$line"
  if ! slug_ok "$slug"; then
    echo "BAD SLUG: '$slug'; a slug is letters, digits, dots, underscores and dashes, opening with a letter or digit, or /load cannot unpark it"
  elif [[ -e "$CLAUDE_DIR/$WORK_PARKED/$slug" ]]; then
    echo "TAKEN: $WORK_PARKED/$slug"
    p="$CLAUDE_DIR/$WORK_PARKED/$slug"
    [[ -f "$p/plan.md" ]] && echo "  $(head -n1 "$p/plan.md" | tr -d '\r')"
    [[ -f "$p/handoff.md" ]] && tr -d '\r' < "$p/handoff.md" | grep -m1 '^\*\*Blocked on:\*\*' | sed 's/^/  /'
    n=2; while [[ -e "$CLAUDE_DIR/$WORK_PARKED/$slug-$n" ]]; do n=$((n + 1)); done
    echo "free: $WORK_PARKED/$slug-$n"
  else echo "free: $WORK_PARKED/$slug"; fi
fi
# Printed so step 1 decides on this line, never on a blocker the session infers from the plan. The
# event words keep "it can wait until the vendor ships 2.0" a blocker.
given="$(printf '%s' "${BLOCKED_LINE:-$*}" | tr -d '\r' | tr '\n' ' ' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
if [[ -z "$given" ]]; then echo "blocker: none given"
else
  echo "blocker: $given"
  low="$(tr '[:upper:]' '[:lower:]' <<<"$given")"
  vague='^(nothing( (in particular|really|specific|much))?|none|no blocker|not blocked|n/?a|later|whenever|someday|no rush|not now|not sure|unsure|unknown|dunno|i don.?t know|it can wait|can wait|just parking( it)?)([[:space:]]*[[:punct:]].*)?$'
  phrase='nothing in particular|it can wait|no rush|nothing blocks'
  event='[0-9#`]|(^|[^a-z])(until|when|after|once|merged?|released?|ships?|lands?|replies|answers?)([^a-z]|$)'
  if [[ "$low" =~ $vague || "$low" =~ $phrase ]] && [[ ! "$low" =~ $event ]]; then
    echo "NOT AN EVENT: '$given' names nothing that would unblock it; park nothing (step 1)"
  fi
fi
for d in "$PROJECT_DIR" "$CLAUDE_DIR"; do
  echo "== $(tool_path "$d") ($(git -C "$d" branch --show-current 2>/dev/null || echo 'not a git repo'))"
  git -C "$d" status --short 2>/dev/null
done
exit 0
