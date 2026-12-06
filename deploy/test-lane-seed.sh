#!/usr/bin/env bash
# Publish a batch of INVENTED twins to twins/test/ — standing in for
# HeyU's shipper so the test lane can be exercised before their side is
# wired up.
#
#   deploy/test-lane-seed.sh [count] [seed] [batch-id]
#   deploy/test-lane-seed.sh 40 1
#
# THIS SCRIPT WRITES TO THE BUCKET. It is the one tool in the clean-room
# family that does, which is why it is named for the lane and refuses to
# run on any other. It pins LM_COURIER_LANE=test before loading anything
# and asserts it again in Lisp, so there is no path by which invented
# people reach twins/v1/ and the production pool.
set -euo pipefail
cd "$(dirname "$0")/.."
count="${1:-40}"
seed="${2:-1}"
batch="${3:-0}"

set -a
[ -r /etc/lovemotion/batch-test.env ] && . /etc/lovemotion/batch-test.env
LM_COURIER_LANE=test
set +a

exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload (list :lovemotion/transport :lovemotion/cohort) :silent t)' \
  --eval "
(let ((lane (lovemotion.transport:lane)))
  (unless (string= lane \"test\")
    (error \"test-lane-seed refuses lane ~s: this publishes INVENTED people, ~
            and they must never reach the production twins prefix.\" lane))
  (let* ((count $count) (seed $seed)
         (batch-id (if (plusp $batch) $batch (+ 900000 seed)))
         (now (get-universal-time))
         (twins (lovemotion.cohort:make-cohort :size count :seed seed))
         (transport (lovemotion.transport:make-spaces-transport-from-env))
         (key (lovemotion.transport:twin-batch-key batch-id now)))
    (lovemotion.transport:courier-put
     transport key
     (lovemotion.courier:twins->bytes twins :batch-id batch-id
                                            :generated-at now))
    (format t \"published ~d invented twins to ~a~%\" count key)
    (format t \"batch-id ~d (900000+seed, so a seeded batch is self-identifying ~
               and cannot collide with HeyU's numbering)~%\" batch-id)))"
