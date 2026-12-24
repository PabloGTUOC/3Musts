#!/usr/bin/env bash
# Build the API image for the NAS (linux/amd64), copy it over SSH (no registry needed),
# pin the new tag in the NAS .env, and restart the stack. Migrations run on API start.
#
#   NAS_SSH=root@<nas-ip> NAS_DIR=/srv/.../docker-data/3Musts/deploy ./deploy/ship-to-nas.sh
set -euo pipefail

: "${NAS_SSH:?set NAS_SSH, e.g. root@192.168.x.x}"
: "${NAS_DIR:?set NAS_DIR to the stack directory on the NAS}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Working tree is dirty; commit first so the image tag matches a commit." >&2
  exit 1
fi

TAG="$(git rev-parse --short HEAD)"
IMAGE="3musts-api:${TAG}"

docker buildx build --platform linux/amd64 -f services/api/Dockerfile -t "${IMAGE}" --load .
docker save "${IMAGE}" | gzip | ssh "${NAS_SSH}" 'gunzip | docker load'

# Keep the NAS copies of the compose file and scripts in sync with the repo.
scp -q deploy/docker-compose.yml deploy/backup.sh deploy/restore-test.sh "${NAS_SSH}:${NAS_DIR}/"

ssh "${NAS_SSH}" "set -e; cd '${NAS_DIR}' \
  && sed -i 's|^API_IMAGE=.*|API_IMAGE=${IMAGE}|' .env \
  && docker compose up -d --no-build \
  && for i in \$(seq 1 30); do docker compose ps 3musts-api --format '{{.Status}}' | grep -q healthy && break; sleep 2; done \
  && docker compose ps --format '{{.Name}} {{.Status}}'"

echo "Deployed ${IMAGE}."
