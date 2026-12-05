#!/usr/bin/env bash
# The tuning instrument: one cohort through TWO engine configurations,
# reporting WHO MOVED. Not a test — nothing passes, nothing fails,
# nothing is re-blessed. The output is for arguing with.
#
#   deploy/cohort-diff.sh [size] [seed] <scenario-B> [scenario-A]
#
#   deploy/cohort-diff.sh 1000 1 floor-1        # what the coverage floor did
#   deploy/cohort-diff.sh 600 1 attachment-v0   # what attachment v1 did
#   deploy/cohort-diff.sh 600 1 k-2             # what raising k would do
#   deploy/cohort-diff.sh 600 1 k-2 k-0         # any two arms, not just vs live
#
# A defaults to the live configuration, so the usual question — "what
# would this change do?" — is one word.
#
# READ THE "the bar" SECTION FIRST. Mean scores drifting is interesting;
# introductions appearing and disappearing is the product. A pair moving
# 0.74 -> 0.76 is an introduction the change CREATES.
#
# Both config knobs and MATRIX CONTENTS can be varied: matrix-for reads
# the matrix defparameters at call time, so an arm can rebind them and
# answer "what would v2 do?" before any of the four writes a real flip
# needs. (In such a run the payload's version stamp is a lie — harmless,
# since nothing here builds a payload for anybody.)
#
# No database, no network, no credentials, nothing sent anywhere.
# Deterministic: the cohort comes from (size, seed) alone, so a
# surprising diff travels as two numbers plus a scenario name.
# Measured on this box: 1000 twins ~1.8s.
set -euo pipefail
cd "$(dirname "$0")/.."

list_scenarios () {
  exec sbcl --noinform --non-interactive \
    --load "$HOME/.quicklisp/setup.lisp" \
    --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
    --eval '(ql:quickload :lovemotion/cohort :silent t)' \
    --eval '(format t "~&known scenarios:~%~{  ~a~%~}"
                     (lovemotion.cohort:scenario-names))'
}

if [ "$#" -lt 3 ]; then
  echo "usage: $(basename "$0") [size] [seed] <scenario-B> [scenario-A]" >&2
  echo >&2
  list_scenarios
fi

export LM_DIFF_SIZE="$1"
export LM_DIFF_SEED="$2"
export LM_DIFF_B="$3"
export LM_DIFF_A="${4:-baseline}"
export LM_DIFF_BAR="${LM_DIFF_BAR:-0.75}"
export LM_DIFF_TOP="${LM_DIFF_TOP:-12}"

exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/cohort :silent t)' \
  --eval '(lovemotion.cohort:cohort-diff-cli)'
