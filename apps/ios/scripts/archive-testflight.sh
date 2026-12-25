#!/usr/bin/env bash
set -euo pipefail

NO_UPLOAD=false
for arg in "$@"; do
  case "$arg" in
    --no-upload)
      NO_UPLOAD=true
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--no-upload]" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_NUMBER="$(date +%Y%m%d%H%M)"
WORK_DIR="${TMPDIR:-/tmp}/3m-archive-${BUILD_NUMBER}"
ARCHIVE_PATH="${WORK_DIR}/ThreeMusts.xcarchive"
EXPORT_PATH="${WORK_DIR}/export"
EXPORT_OPTIONS_PLIST="${IOS_DIR}/ExportOptions.plist"
TEMP_EXPORT_PLIST=""

cleanup() {
  if [[ -n "$TEMP_EXPORT_PLIST" && -f "$TEMP_EXPORT_PLIST" ]]; then
    rm -f "$TEMP_EXPORT_PLIST"
  fi
}
trap cleanup EXIT

cd "$IOS_DIR"

echo "==> Generating Xcode project via xcodegen..."
xcodegen generate

if [[ "$NO_UPLOAD" == true ]]; then
  TEMP_EXPORT_PLIST="${WORK_DIR}/ExportOptions-DryRun.plist"
  mkdir -p "$WORK_DIR"
  sed 's|<string>upload</string>|<string>export</string>|' "$EXPORT_OPTIONS_PLIST" > "$TEMP_EXPORT_PLIST"
  EXPORT_OPTIONS_PLIST="$TEMP_EXPORT_PLIST"
fi

mkdir -p "$WORK_DIR"

echo "==> Archiving ThreeMusts (Release, build ${BUILD_NUMBER})..."
xcodebuild archive \
  -project ThreeMusts.xcodeproj \
  -scheme ThreeMusts \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/3m-dd \
  -archivePath "$ARCHIVE_PATH" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

echo "==> Exporting archive (no-upload=${NO_UPLOAD})..."
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$EXPORT_OPTIONS_PLIST" \
  -allowProvisioningUpdates

echo "==> Done. Archive: ${ARCHIVE_PATH}"
if [[ "$NO_UPLOAD" == true ]]; then
  echo "==> Exported IPA directory: ${EXPORT_PATH}"
fi
