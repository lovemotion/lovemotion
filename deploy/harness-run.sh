#!/usr/bin/env bash
# Clean-room harness (CLAUDE.md Next Action #5): run the engine over
# the live pool (read-only) or a twins/v1 batch file, print the report,
# ship NOTHING. Safe to run on the droplet any time.
#
#   deploy/harness-run.sh                  # live pool, top 40 pairs
#   deploy/harness-run.sh '' all           # live pool, every pair
#   deploy/harness-run.sh bench.msgpack    # a twins/v1 batch file
set -euo pipefail
cd "$(dirname "$0")/.."
# DB creds: /etc/lovemotion/env (danny-readable), Spaces-free.
# Repo .env on top for anything local. No LM_SPACES_* needed — the
# harness has no transport.
set -a
[ -r /etc/lovemotion/env ] && . /etc/lovemotion/env
[ -f .env ] && . ./.env
# /etc/lovemotion/env predates v0 and still names the retired
# rules-engine DB; same role + password, wrong database. Pin v0.
LM_DB_NAME=lovemotion_v0
set +a
export LM_HARNESS_FILE="${1:-}"
export LM_HARNESS_TOP="${2:-40}"
exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/harness :silent t)' \
  --eval '(lovemotion.harness:harness-run-cli)'
