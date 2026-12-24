#!/usr/bin/env bash
set -euo pipefail
# Dumps contain password hashes and tokens: owner-only files.
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "${SCRIPT_DIR}/.env" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "${SCRIPT_DIR}/.env"
  set +a
fi

BACKUP_DIR="${BACKUP_DIR:-/srv/remotemount/MyCloudNAS/3musts-backups}"
# The backup NAS mount that BACKUP_DIR lives on. The guard checks this, not BACKUP_DIR itself.
BACKUP_MOUNT="${BACKUP_MOUNT:-/srv/remotemount/MyCloudNAS}"
POSTGRES_USER="${POSTGRES_USER:-postgres}"
POSTGRES_DB="${POSTGRES_DB:-threemusts}"

is_mountpoint() {
  local target="$1"
  if command -v mountpoint >/dev/null 2>&1; then
    mountpoint -q "${target}"
    return $?
  fi
  if command -v findmnt >/dev/null 2>&1; then
    findmnt -M "${target}" >/dev/null 2>&1
    return $?
  fi
  return 1
}

if [[ "${BACKUP_ALLOW_NON_MOUNT:-0}" != "1" ]]; then
  if ! is_mountpoint "${BACKUP_MOUNT}"; then
    echo "Error: BACKUP_MOUNT (${BACKUP_MOUNT}) is not mounted; aborting backup." >&2
    exit 1
  fi
  case "${BACKUP_DIR}/" in
    "${BACKUP_MOUNT}/"*) ;;
    *)
      echo "Error: BACKUP_DIR (${BACKUP_DIR}) is not inside BACKUP_MOUNT (${BACKUP_MOUNT}); aborting backup." >&2
      exit 1
      ;;
  esac
fi

DAILY_DIR="${BACKUP_DIR}/daily"
MONTHLY_DIR="${BACKUP_DIR}/monthly"
mkdir -p "${DAILY_DIR}" "${MONTHLY_DIR}"

TODAY="$(date +%Y-%m-%d)"
DAY_OF_MONTH="$(date +%d)"
DAILY_FILE="${DAILY_DIR}/3musts-${TODAY}.dump"
TMP_FILE="${DAILY_DIR}/.3musts-${TODAY}.dump.tmp.$$"

cleanup() {
  rm -f "${TMP_FILE}"
}
trap cleanup EXIT

docker compose -f "${SCRIPT_DIR}/docker-compose.yml" exec -T 3musts-db \
  pg_dump -Fc -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" > "${TMP_FILE}"

if [[ ! -s "${TMP_FILE}" ]]; then
  echo "Error: pg_dump produced an empty file; aborting backup." >&2
  exit 1
fi

mv "${TMP_FILE}" "${DAILY_FILE}"
echo "Created daily backup: ${DAILY_FILE}"

if [[ "${DAY_OF_MONTH}" == "01" ]]; then
  MONTH_STAMP="$(date +%Y-%m)"
  MONTHLY_FILE="${MONTHLY_DIR}/3musts-${MONTH_STAMP}.dump"
  TMP_MONTHLY="${MONTHLY_DIR}/.3musts-${MONTH_STAMP}.dump.tmp.$$"
  cp "${DAILY_FILE}" "${TMP_MONTHLY}"
  mv "${TMP_MONTHLY}" "${MONTHLY_FILE}"
  echo "Created monthly backup: ${MONTHLY_FILE}"
fi

prune_old_dumps() {
  local dir="$1"
  local keep="$2"
  local idx=0
  while IFS= read -r file; do
    [[ -z "${file}" ]] && continue
    idx=$((idx + 1))
    if (( idx > keep )); then
      rm -f "${file}"
    fi
  done < <(ls -1t "${dir}"/3musts-*.dump 2>/dev/null || true)
}

prune_old_dumps "${DAILY_DIR}" 14
prune_old_dumps "${MONTHLY_DIR}" 12
