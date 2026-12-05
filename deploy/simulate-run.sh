#!/usr/bin/env bash
# Simulate a match handoff, end to end, on this box alone.
#
#   deploy/simulate-run.sh [size] [seed] [top]
#   deploy/simulate-run.sh              # 200 invented people, seed 1
#   deploy/simulate-run.sh 500 7 all    # 500, seed 7, every pair listed
#
# Invented people in -> engine -> the report AND the exact matches/v1
# payload the courier would have carried, written to sim/ as a local
# file. Nothing is shipped and nothing CAN be: lovemotion/harness
# depends on lovemotion/courier (the codec) and not on
# lovemotion/transport (the network), so there is no code path from
# here to the bucket. Serializing is not shipping.
#
# WHY A FILE AND NOT A WIRE-UP: the courier was never a connection
# either. HeyU writes objects to twins/v1 and we poll; we write
# matches/v1 and they poll. So the file below is the SAME artifact the
# bucket would carry, minus the automated copy — and the automated copy
# is the one part already tested on every push (lovemotion/transport-test
# runs the whole loop through a local directory).
#
# This needs no database and no credentials: the pool comes from the
# seed. That is deliberate — nothing to set up, nothing to leak, and the
# run reproduces anywhere from two numbers.
set -euo pipefail
cd "$(dirname "$0")/.."

SIZE="${1:-200}"
SEED="${2:-1}"
TOP="${3:-40}"

mkdir -p sim
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="sim/matches-cohort${SIZE}-seed${SEED}-${STAMP}.msgpack"

# No DB creds sourced on purpose — cohort mode never opens a connection.
export LM_HARNESS_COHORT="$SIZE"
export LM_HARNESS_SEED="$SEED"
export LM_HARNESS_TOP="$TOP"
export LM_HARNESS_EMIT="$OUT"
export LM_HARNESS_FILE=""

exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/harness :silent t)' \
  --eval '(lovemotion.harness:harness-run-cli)'
