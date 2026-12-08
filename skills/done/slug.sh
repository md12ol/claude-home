#!/usr/bin/env bash
# Steps 0 and 1 of /done: the archive slug, checked against the archive before anything is written.
#
#     bash slug.sh                  # step 0: the plan's slug
#     SLUG='<slug>' bash slug.sh    # step 1: the slug the argument gave
#
# Prints `slug=<slug> from=argument` for SLUG, else planlib.sh's plan_slug:
# `slug=<slug> from=branch` when the plan names a branch (the name without its <n>- prefix, or its
# <owner>_ prefix where BRANCH_PATTERN has one, so 14-add-export gives add-export), else
# `slug=<slug> from=heading` from the heading's objective (plan_title), or `NO PLAN: <path>` when
# $WORK_CURRENT has no plan.md. The slug is lowercase [a-z0-9-]. When its archive directory
# (archive.sh's: work/archive/<YYYY-MM>_<slug>, or the slug itself when it carries its year-month)
# exists, `TAKEN: <dir> exists; slug=<slug>-<n>` follows, the first <n> from 2 whose directory is
# free: that is the slug to archive under. A slug planlib's slug_ok refuses (a path, `..`, a
# space, an empty heading) gets `BAD SLUG: ...` instead.
set -uo pipefail
# shellcheck source=../env-lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../env-lib.sh"
[[ -n "${CLAUDE_DIR:-}" ]] || { echo "STOP: no .claude/ above $PWD"; exit 1; }
if [[ -n "${SLUG:-}" ]]; then s="$SLUG"; echo "slug=$s from=argument"
else
  plan="$CLAUDE_DIR/$WORK_CURRENT/plan.md"
  [[ -f "$plan" ]] || { echo "NO PLAN: $(tool_path "$plan")"; exit 0; }
  # shellcheck source=../save/planlib.sh
  . "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
  s="$(plan_slug "$plan")"; echo "slug=$s"; s="${s%% *}"
fi
# shellcheck source=../save/planlib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save/planlib.sh"
slug_ok "$s" || { echo "BAD SLUG: '$s' is not one directory name ([A-Za-z0-9][A-Za-z0-9._-]*): give one as the argument"; exit 0; }
dir() { if [[ "$1" =~ ^[0-9]{4}-[0-9]{2}_ ]]; then echo "work/archive/$1"; else echo "work/archive/$(date +%Y-%m)_$1"; fi; }
if [[ -e "$CLAUDE_DIR/$(dir "$s")" ]]; then
  n=2; while [[ -e "$CLAUDE_DIR/$(dir "$s-$n")" ]]; do n=$((n + 1)); done
  echo "TAKEN: $(dir "$s") exists; slug=$s-$n"
fi
exit 0
