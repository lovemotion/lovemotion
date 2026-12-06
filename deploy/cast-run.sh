#!/usr/bin/env bash
# The standing cast: 24 invented people, run through the engine, reported
# in names. Pure — no DB, no network, no credentials, no transport
# dependency. Nothing here can send anything to anybody.
#
#   deploy/cast-run.sh            # roster + matches + hypotheses
#   LM_CAST_ROSTER=0 deploy/cast-run.sh   # skip the roster, just results
#
# Exits non-zero if a hypothesis was surprised. That is a prompt to
# argue, NOT a test failure — this is not in CI on purpose.
set -euo pipefail
cd "$(dirname "$0")/.."
exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/cast :silent t)' \
  --eval '(lovemotion.cast:cast-report-cli)'
