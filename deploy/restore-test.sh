#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <dumpfile>" >&2
  exit 1
fi

DUMP_FILE="$1"
if [[ ! -f "${DUMP_FILE}" ]]; then
  echo "Error: Dump file not found: ${DUMP_FILE}" >&2
  exit 1
fi

CONTAINER_NAME="3musts-restore-test-$$"
RESTORE_USER="postgres"
RESTORE_DB="threemusts_restore"
RESTORE_PASSWORD="restore-test-password"

cleanup() {
  docker rm -f "${CONTAINER_NAME}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker run -d \
  --name "${CONTAINER_NAME}" \
  -e "POSTGRES_USER=${RESTORE_USER}" \
  -e "POSTGRES_PASSWORD=${RESTORE_PASSWORD}" \
  -e "POSTGRES_DB=${RESTORE_DB}" \
  postgres:16-alpine >/dev/null

# The postgres image starts a temporary server for init, stops it, then starts the real one.
# pg_isready can succeed during the temporary phase, so wait for init to finish first.
for _ in $(seq 1 60); do
  if docker logs "${CONTAINER_NAME}" 2>&1 | grep -q "PostgreSQL init process complete" \
    && docker exec "${CONTAINER_NAME}" pg_isready -U "${RESTORE_USER}" -d "${RESTORE_DB}" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

if ! docker exec "${CONTAINER_NAME}" pg_isready -U "${RESTORE_USER}" -d "${RESTORE_DB}" >/dev/null 2>&1; then
  echo "Error: Throwaway PostgreSQL container failed to become ready." >&2
  exit 1
fi

docker cp "${DUMP_FILE}" "${CONTAINER_NAME}:/tmp/backup.dump"
docker exec "${CONTAINER_NAME}" pg_restore \
  -U "${RESTORE_USER}" \
  -d "${RESTORE_DB}" \
  --no-owner \
  --no-acl \
  --exit-on-error \
  /tmp/backup.dump

echo "Restore verification row counts for ${DUMP_FILE}:"
docker exec "${CONTAINER_NAME}" psql -U "${RESTORE_USER}" -d "${RESTORE_DB}" -c "
  SELECT 'users' AS table_name, COUNT(*) AS row_count FROM users
  UNION ALL
  SELECT 'rep_entries', COUNT(*) FROM rep_entries
  UNION ALL
  SELECT 'daily_plans', COUNT(*) FROM daily_plans;
"
