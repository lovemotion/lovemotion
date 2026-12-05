#!/usr/bin/env bash
# Load a synthetic cohort into lovemotion_lab and run the full DB path
# over it: create a run, freeze the pool, score, persist, then replay
# the run from its own frozen inputs and check it came back identical.
#
#   deploy/lab-run.sh              # 200 twins, seed 1, lab reset first
#   deploy/lab-run.sh 500 7        # 500 twins, seed 7
#   LM_LAB_KEEP=1 deploy/lab-run.sh 50   # add to what's there
#
# One-time setup:  scripts/create-lab-db.sh
#
# This writes ONLY to lovemotion_lab. LM_DB_NAME is pinned below, and
# lovemotion.lab refuses outright if the connected database name does
# not contain "lab" — so a stray environment cannot put invented people
# into the live pool. Nothing is shipped: lovemotion/lab does not
# depend on lovemotion/transport.
#
# For the engine without a database, use deploy/cohort-report.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

set -a
# DB credentials (role + password). This file predates v0 and names the
# retired rules-engine database, so the name is overridden right after.
[ -r /etc/lovemotion/env ] && . /etc/lovemotion/env
[ -f .env ] && . ./.env
LM_DB_NAME=lovemotion_lab
set +a

export LM_LAB_SIZE="${1:-200}"
export LM_LAB_SEED="${2:-1}"

exec sbcl --dynamic-space-size 900 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/lab :silent t)' \
  --eval '(lovemotion.lab:lab-cli)'
