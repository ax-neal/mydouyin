#!/usr/bin/env bash
# One-shot build of the iOS app: Go core -> Xcode project -> .ipa/.app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/ios/MyDouyinTV"

echo "[1/3] Building Go core..."
bash "$ROOT/ios/build-ios-core.sh"

echo "[2/3] Generating Xcode project..."
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen not found. Install with: brew install xcodegen" >&2
  exit 1
fi
(cd "$APP" && xcodegen generate)

echo "[3/3] Building MyDouyinTV..."
(cd "$APP" && \
  xcodebuild -project MyDouyinTV.xcodeproj -scheme MyDouyinTV \
    -configuration Release -sdk iphoneos \
    -derivedDataPath build/DerivedData \
    CODE_SIGNING_ALLOWED=NO build)

echo "Done. App at: $APP/build/DerivedData/Build/Products/Release-iphoneos/MyDouyinTV.app"
