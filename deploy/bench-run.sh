#!/usr/bin/env bash
# The bench: run the matching engine over nineteen invented people and
# print the scoreboard. About a second.
#
#   deploy/bench-run.sh
#
# No database, no network, no credentials, no other machine, and
# nothing is ever sent anywhere — the system this loads is the pure
# engine, which has no I/O in it at all.
#
# This is the normal way to test matching. If you want to look at
# individual pair scores and per-axis detail instead of pass/fail, use
# deploy/harness-run.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/bench :silent t)' \
  --eval '(unless (lovemotion.bench:bench-test) (sb-ext:exit :code 1))'
