#!/usr/bin/env bash
# Create (or rebuild) lovemotion_lab — the throwaway database for the
# clean room.
#
#   scripts/create-lab-db.sh          # create if absent
#   scripts/create-lab-db.sh --reset  # DROP and rebuild from scratch
#
# WHY A SECOND DATABASE
# This working directory is also the production droplet, and
# lovemotion_v0 is the live database the nightly courier batch feeds.
# That made two things awkward: every DB-path experiment risked real
# rows, and the destructive integration tests (db-test, batch-test,
# which TRUNCATE) could only ever run in CI.
#
# lovemotion_lab is a real peer of prod — same schema.sql, same
# seed-v0.sql, same role — so the adapter, the as-of read, the runs
# table and replay all behave identically. It just holds invented
# people, and nothing ships out of it: the courier batch is pointed at
# lovemotion_v0 by /etc/lovemotion/batch.env and never reads this one.
#
# Built as the lovemotion role, exactly the way CI builds its throwaway
# Postgres, so table ownership matches and reads do not fail on
# permissions.
set -euo pipefail
cd "$(dirname "$0")/.."

DB=lovemotion_lab
PROD=lovemotion_v0

if [ "$DB" = "$PROD" ]; then
  echo "refusing: lab database name collides with production" >&2
  exit 1
fi

exists() {
  sudo -u postgres psql -tAc \
    "SELECT 1 FROM pg_database WHERE datname = '$DB'" | grep -q 1
}

if [ "${1:-}" = "--reset" ]; then
  if exists; then
    echo "dropping $DB"
    sudo -u postgres dropdb "$DB"
  fi
elif exists; then
  echo "$DB already exists; use --reset to rebuild it"
  exit 0
fi

echo "creating $DB owned by lovemotion"
sudo -u postgres createdb -O lovemotion "$DB"

echo "applying schema + seed as the lovemotion role"
PGPASSWORD="${LM_DB_PASS:?set LM_DB_PASS (set -a && . /etc/lovemotion/env)}" \
  psql -h localhost -U lovemotion -d "$DB" -q -v ON_ERROR_STOP=1 \
  -f scripts/schema.sql -f scripts/seed-v0.sql

echo "done. point tools at it with LM_DB_NAME=$DB"
