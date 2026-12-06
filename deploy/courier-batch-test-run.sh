#!/usr/bin/env bash
# One courier batch on the TEST LANE: drain twins/test/, run matching if
# anything new arrived, ship matches/test/. Invoked by
# lovemotion-batch-test.timer; environment from
# /etc/lovemotion/batch-test.env via the service unit.
#
# This is a SEPARATE lane from production, not a different mode of it:
#   twins/test/  -> lovemotion_lab -> matches/test/
# lovemotion.batch:assert-lane refuses the run outright if the lane and
# the database disagree, so a wrong line in the env file is a loud
# failure rather than invented people entering the real pool.
#
# Shipping on this lane is ON (LM_COURIER_SHIP=1 in the env file) — that
# is the point of a test lane: HeyU must be able to read what we wrote.
# Nothing it writes is read by HeyU's production path.
set -euo pipefail
cd "$(dirname "$0")/.."
exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/batch :silent t)' \
  --eval '(let ((result (lovemotion.batch:courier-batch-run/retry)))
            (format t "courier-batch-run[~a -> ~a]: drained ~d, ship ~:[off~;on~]~@[, shipped ~a~]~%"
                    (getf result :lane) (getf result :database)
                    (length (getf result :drained))
                    (getf result :shipped)
                    (getf result :shipped-key)))'
