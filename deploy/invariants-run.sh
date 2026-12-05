#!/usr/bin/env bash
# The layers that never need re-blessing. About four seconds.
#
#   deploy/invariants-run.sh
#
# PROPERTIES — the engine compared against ITSELF under a controlled
# mutation (symmetry, determinism, confidence monotonicity, veto and
# coverage-floor absoluteness, payload shape). No ground truth needed,
# so no invented couple ever has to be adjudicated, and no ruling or
# knob change can make these stale. Tune k freely; they stay green or
# you have a real bug.
#
# COVERAGE — is every active matrix cell reached, does every finding
# code actually ship, is every shipped code documented in FINDINGS.md,
# and is every reject branch taken. Mute matrix cells (scoring at or
# above the low band with nothing to say to HeyU) fail unless they are
# on an explicit list; the three open conflict-style cells print as
# open questions instead, the same way the bench prints :unruled cases.
#
# No database, no network, no credentials, nothing sent anywhere: the
# systems loaded here are pure and have no lovemotion/transport
# dependency.
#
# Companions: deploy/bench-run.sh (did the engine change its mind about
# a PERSON?) and deploy/cohort-report.sh (what does it do to a
# population?).
set -euo pipefail
cd "$(dirname "$0")/.."
exec sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/invariants :silent t)' \
  --eval '(let ((p (lovemotion-properties:properties-test))
                (c (progn (terpri) (lovemotion-coverage:coverage-test))))
            (unless (and p c) (sb-ext:exit :code 1)))'
