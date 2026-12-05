#!/usr/bin/env bash
# Generate a synthetic cohort, run the engine over it, and describe the
# result. Entirely in memory: no database, no network, no credentials,
# and no transport in the dependency graph, so nothing can be shipped.
#
#   deploy/cohort-report.sh                # 200 twins, seed 1
#   deploy/cohort-report.sh 500            # 500 twins, seed 1
#   deploy/cohort-report.sh 200 7          # 200 twins, seed 7
#
# A seed reproduces a cohort exactly, so an interesting run can be
# handed on as two numbers. These people do not exist; ids are
# tw_lab_<seed>_<n>.
#
# Pairs grow as n^2/2, so cost is quadratic. Measured on this droplet
# (1 GB, sharing with nginx and Postgres), peak RSS and wall clock:
#    200 twins     18k pairs    0.5s     86 MB
#    400 twins     74k pairs    0.7s     86 MB
#   1000 twins    461k pairs    2.4s    174 MB
#   2000 twins   1.83M pairs   12.4s    551 MB   <- near the limit
# 1000 is comfortable and plenty for reading a distribution. Above
# ~2000 this box will start swapping against Postgres.
set -euo pipefail
cd "$(dirname "$0")/.."
SIZE="${1:-200}"
SEED="${2:-1}"
exec sbcl --dynamic-space-size 900 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/cohort :silent t)' \
  --eval "(progn (lovemotion.cohort:cohort-report :size $SIZE :seed $SEED) (values))"
