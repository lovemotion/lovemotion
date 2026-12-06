#!/usr/bin/env bash
# One courier batch on the PRODUCTION lane: drain twins/v1, run matching
# if anything new arrived, ship matches/v1. Invoked by
# lovemotion-batch.timer (DISABLED by Danny's decision); the
# LM_DB_* / LM_SPACES_* environment comes from /etc/lovemotion/batch.env
# via the service unit. Exit status is the batch's: a poison batch or
# dead courier fails loudly and shows in systemctl status. Transient
# courier failures are retried in Lisp (courier-batch-run/retry);
# --noinform keeps the SBCL banner out of the journal.
set -euo pipefail
cd "$(dirname "$0")/.."
exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/batch :silent t)' \
  --eval '(let ((result (lovemotion.batch:courier-batch-run/retry)))
            (format t "courier-batch-run[~a -> ~a]: drained ~d, ship ~:[OFF~;on~]~@[, shipped ~a~]~%"
                    (getf result :lane) (getf result :database)
                    (length (getf result :drained))
                    (getf result :shipped)
                    (getf result :shipped-key))
            (unless (getf result :shipped)
              (format t "NOTE: LM_COURIER_SHIP is not set, so this run shipped NOTHING.~%~
                         Draining, matching and persisting all happened. Add~%~
                         LM_COURIER_SHIP=1 to /etc/lovemotion/batch.env to ship.~%")))'
