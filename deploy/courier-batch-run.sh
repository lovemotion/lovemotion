#!/usr/bin/env bash
# One courier batch on the PRODUCTION lane: drain twins/v1, run matching
# if anything new arrived, ship matches/v1. Invoked by
# lovemotion-batch.timer (every 15 min). The LM_DB_* / LM_SPACES_* /
# LM_COURIER_* environment comes from /etc/lovemotion/batch.env via the
# service unit — never sourced by hand, so credentials stay in one file
# owned by root.
#
# Exit status is the batch's, so a poison batch or a dead courier fails
# loudly and shows in `systemctl status`. Transient courier failures are
# retried in Lisp (courier-batch-run/retry). --noinform keeps the SBCL
# banner out of the journal.
#
# Output handling: everything SBCL prints goes to the journal verbatim,
# including backtraces — that is how the 2026-11-16 Spaces failure was
# diagnosed, so it must not be swallowed. In addition, one line per tick
# is appended to courier/log, so "is the loop running?" is a `cat` and
# not a journalctl incantation.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p courier

log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" >> courier/log; }

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

rc=0
sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/batch :silent t)' \
  --eval '(let ((result (lovemotion.batch:courier-batch-run/retry)))
            (format t "RESULT[~a -> ~a] drained ~d, ship ~:[OFF~;on~]~@[, shipped ~a~]~%"
                    (getf result :lane) (getf result :database)
                    (length (getf result :drained))
                    (getf result :shipped)
                    (getf result :shipped-key))
            (unless (getf result :shipped)
              (format t "NOTE: LM_COURIER_SHIP is not set, so this run shipped NOTHING.~%~
                         Draining, matching and persisting all happened. Set~%~
                         LM_COURIER_SHIP=1 in /etc/lovemotion/batch.env to ship.~%")))' \
  >"$tmp" 2>&1 || rc=$?

# The journal gets everything, always.
cat "$tmp"

# courier/log gets one line.
summary="$(grep -m1 '^RESULT' "$tmp" || true)"
if [ "$rc" -ne 0 ]; then
  log "FAILED rc=$rc — see: journalctl -u lovemotion-batch -n 50"
elif [ -n "$summary" ]; then
  log "${summary#RESULT}"
else
  log "ok (no summary line; see journal)"
fi
exit "$rc"
