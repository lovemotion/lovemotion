#!/usr/bin/env bash
# The internal nightly run: the standing cast + a FRESH cohort each night,
# checked against population assertions. See src/watch.lisp for why the
# seed comes from the date.
#
# Deliberately sources NO environment file. This needs no DB password, no
# Spaces key, no network — and not reading those files is a stronger
# statement than reading them and not using them.
#
#   deploy/watch-run.sh              # 1000 twins, seed from today's date
#   LM_WATCH_SEED=777 deploy/watch-run.sh    # reproduce a specific night
#   LM_WATCH_SIZE=200 deploy/watch-run.sh    # smaller/faster
#
# Exits non-zero if anything was surprised. Reports land in watch/
# (gitignored) and the last line of each is appended to watch/log.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p watch
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
out="watch/watch-${stamp}.txt"

rc=0
sbcl --dynamic-space-size 700 --noinform --non-interactive \
  --load "$HOME/.quicklisp/setup.lisp" \
  --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
  --eval '(ql:quickload :lovemotion/watch :silent t)' \
  --eval '(lovemotion.watch:watch-run-cli)' >"$out" 2>&1 || rc=$?

# Journal gets the verdict; the file keeps the detail.
if [ "$rc" -eq 0 ]; then
  echo "$(date -u +%FT%TZ) HELD      $(basename "$out")" | tee -a watch/log
else
  echo "$(date -u +%FT%TZ) SURPRISED $(basename "$out")" | tee -a watch/log
  echo "--- surprises ---"
  grep -A1 "SURPRISE" "$out" || true
fi
# Keep the last 60 nights, not every night since forever.
ls -1t watch/watch-*.txt 2>/dev/null | tail -n +61 | xargs -r rm --
exit "$rc"
