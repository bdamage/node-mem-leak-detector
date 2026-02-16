#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT_DIR/NodeMemLeakDetector.xcodeproj"
SCHEME="NodeMemLeakDetector"
CONFIGURATION="Release"
ARCHIVE_PATH="$ROOT_DIR/build/NodeMemLeakDetector.xcarchive"
EXPORT_PATH="$ROOT_DIR/build/release"
EXPORT_OPTIONS="$ROOT_DIR/scripts/ExportOptions.plist"

echo "Building release archive..."
rm -rf "$ROOT_DIR/build"
mkdir -p "$ROOT_DIR/build"

xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'platform=macOS' \
  -archivePath "$ARCHIVE_PATH" \
  archive

echo "Exporting app..."
if xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$EXPORT_OPTIONS"; then
  echo "Release app exported to: $EXPORT_PATH"
else
  echo "Developer ID export failed. Falling back to local release app from archive..."
  FALLBACK_APP="$ARCHIVE_PATH/Products/Applications/NodeMemLeakDetector.app"
  if [[ ! -d "$FALLBACK_APP" ]]; then
    echo "Archive completed but app bundle was not found at: $FALLBACK_APP"
    exit 1
  fi
  mkdir -p "$EXPORT_PATH"
  rm -rf "$EXPORT_PATH/NodeMemLeakDetector.app"
  cp -R "$FALLBACK_APP" "$EXPORT_PATH/NodeMemLeakDetector.app"
  echo "Local release app copied to: $EXPORT_PATH/NodeMemLeakDetector.app"
  echo "Note: This fallback build is for local use and is not notarized/distribution-ready."
fi
