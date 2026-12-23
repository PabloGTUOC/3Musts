#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}"

API_IMAGE="${API_IMAGE:-ghcr.io/pablogtuoc/3musts-api}"
TAG="${TAG:-$(git rev-parse --short HEAD)}"

docker buildx build \
  --platform linux/amd64 \
  -f services/api/Dockerfile \
  -t "${API_IMAGE}:${TAG}" \
  -t "${API_IMAGE}:latest" \
  --push \
  .
