#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="$ROOT_DIR/build/release/NodeMemLeakDetector.app"
ZIP_PATH="$ROOT_DIR/build/NodeMemLeakDetector.zip"

if [[ ! -d "$APP_PATH" ]]; then
  echo "Release app not found at $APP_PATH"
  echo "Run scripts/build-release.sh first"
  exit 1
fi

if [[ -z "${AC_USERNAME:-}" || -z "${AC_TEAM_ID:-}" || -z "${AC_PASSWORD:-}" ]]; then
  echo "Set AC_USERNAME, AC_TEAM_ID, and AC_PASSWORD (app-specific password)"
  exit 1
fi

echo "Zipping app for notarization..."
/usr/bin/ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"

echo "Submitting to Apple notarization service..."
xcrun notarytool submit "$ZIP_PATH" \
  --apple-id "$AC_USERNAME" \
  --team-id "$AC_TEAM_ID" \
  --password "$AC_PASSWORD" \
  --wait

echo "Stapling notarization ticket..."
xcrun stapler staple "$APP_PATH"

echo "Notarization complete: $APP_PATH"
