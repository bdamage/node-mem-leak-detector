#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "[1/3] Secret pattern scan"
if grep -RInE "BEGIN (RSA|EC|OPENSSH|PGP)? ?PRIVATE KEY|ghp_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_\-]{35}" . \
  --exclude-dir=.git \
  --exclude-dir=build \
  --exclude-dir=DerivedData \
  --exclude=README.md; then
  echo "Potential secrets found. Review output above."
  exit 1
fi

echo "[2/3] Debug build"
xcodebuild -project NodeMemLeakDetector.xcodeproj -scheme NodeMemLeakDetector -configuration Debug -destination 'platform=macOS' build >/tmp/node-mem-preflight-build.log

echo "[3/3] App bundle check"
APP_PATH=$(ls -d "$HOME"/Library/Developer/Xcode/DerivedData/NodeMemLeakDetector-*/Build/Products/Debug/NodeMemLeakDetector.app 2>/dev/null | head -n1 || true)
if [[ -z "$APP_PATH" ]]; then
  echo "Debug app not found in DerivedData"
  exit 1
fi

echo "Preflight passed"
echo "App: $APP_PATH"
