#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$IOS_DIR/../.." && pwd)"

SPEC_PATH="$REPO_ROOT/openapi.yaml"
CONFIG_PATH="$IOS_DIR/ThreeMustsKit/Sources/ThreeMustsAPI/openapi-generator-config.yaml"
OUT_DIR="$IOS_DIR/ThreeMustsKit/Sources/ThreeMustsAPI/Generated"

mkdir -p "$OUT_DIR"

swift run --package-path "$IOS_DIR/Tools" swift-openapi-generator generate \
  --config "$CONFIG_PATH" \
  --output-directory "$OUT_DIR" \
  "$SPEC_PATH"

echo "Generated OpenAPI client in $OUT_DIR"
