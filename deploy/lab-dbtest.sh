#!/usr/bin/env bash
# Run the DESTRUCTIVE integration tests (db-test, batch-test) against
# lovemotion_lab instead of production.
#
#   deploy/lab-dbtest.sh
#
# These tests TRUNCATE every table they touch, including courier state.
# Until the lab database existed they could only run in CI, because the
# only database on this box was the live one — CLAUDE.md said flatly
# "never run them here", and that was right.
#
# They are safe here because:
#   * LM_DB_NAME is pinned to lovemotion_lab below;
#   * this script refuses unless that name ends in _lab;
#   * the courier state they truncate is the LAB's, so the real
#     cursor (parked at batch-000028) is untouched and no stale key
#     can ever be re-drained in production.
#
# They will wipe whatever cohort is loaded in the lab. Reload with
# deploy/lab-run.sh afterwards.
#
# One-time setup:  scripts/create-lab-db.sh
set -euo pipefail
cd "$(dirname "$0")/.."

set -a
[ -r /etc/lovemotion/env ] && . /etc/lovemotion/env
[ -f .env ] && . ./.env
LM_DB_NAME=lovemotion_lab
# The lane must agree with the database, or lovemotion.batch:assert-lane
# refuses the run. It caught this script on its first contact: pinning the
# lab DB while leaving the lane at its v1 default IS a crossed lane, and
# the guard was right to stop it. Shipping stays off regardless — these
# tests use a local-directory transport, never the bucket.
LM_COURIER_LANE=test
LM_COURIER_SHIP=0
set +a

case "$LM_DB_NAME" in
  *_lab|lab) ;;
  *)
    echo "refusing: LM_DB_NAME=$LM_DB_NAME is not a lab database" >&2
    echo "these tests TRUNCATE; they must never point at production" >&2
    exit 1
    ;;
esac

echo "== destructive integration tests against $LM_DB_NAME =="
echo

for system in lovemotion/db-test lovemotion/batch-test; do
  echo "-- $system --"
  sbcl --dynamic-space-size 900 --noinform --non-interactive \
    --load "$HOME/.quicklisp/setup.lisp" \
    --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
    --eval "(ql:quickload :$system :silent t)" \
    --eval "(asdf:test-system :$system)"
  echo "   passed"
  echo
done

echo "all passed. the lab is now empty — reload with deploy/lab-run.sh"
