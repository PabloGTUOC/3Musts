#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/.env" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "${SCRIPT_DIR}/.env"
  set +a
fi

BACKUP_DIR="${BACKUP_DIR:-/srv/remotemount/MyCloudNAS}"
POSTGRES_USER="${POSTGRES_USER:-postgres}"
POSTGRES_DB="${POSTGRES_DB:-threemusts}"

if ! mountpoint -q "${BACKUP_DIR}"; then
  echo "Error: BACKUP_DIR (${BACKUP_DIR}) is not a mountpoint; aborting backup." >&2
  exit 1
fi

DAILY_DIR="${BACKUP_DIR}/daily"
MONTHLY_DIR="${BACKUP_DIR}/monthly"
mkdir -p "${DAILY_DIR}" "${MONTHLY_DIR}"

TODAY="$(date +%Y-%m-%d)"
DAY_OF_MONTH="$(date +%d)"
DAILY_FILE="${DAILY_DIR}/3musts-${TODAY}.dump"

docker compose -f "${SCRIPT_DIR}/docker-compose.yml" exec -T 3musts-db \
  pg_dump -Fc -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" > "${DAILY_FILE}"

if [[ "${DAY_OF_MONTH}" == "01" ]]; then
  MONTH_STAMP="$(date +%Y-%m)"
  cp "${DAILY_FILE}" "${MONTHLY_DIR}/3musts-${MONTH_STAMP}.dump"
fi

# Prune to 14 daily dumps
ls -1t "${DAILY_DIR}"/3musts-*.dump 2>/dev/null | tail -n +15 | xargs -r rm -f

# Prune to 12 monthly dumps
ls -1t "${MONTHLY_DIR}"/3musts-*.dump 2>/dev/null | tail -n +13 | xargs -r rm -f
