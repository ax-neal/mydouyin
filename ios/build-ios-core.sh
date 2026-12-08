#!/usr/bin/env bash
# Build the Go core as a static library for iOS (device + simulator), matching
# tv/android's libmydouyin_core.so but with the C bridge from cmd/tvcore/ios.go.
#
#   ios/MyDouyinTV/build/libmydouyin_core.a      device (arm64)
#   ios/MyDouyinTV/build/libmydouyin_core_sim.a  simulator (arm64 + x86_64)
#
# The header libmydouyin_core.h is generated next to each archive.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/ios/MyDouyinTV/build"
mkdir -p "$OUT"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "iOS core builds need macOS with Xcode and Go's ios toolchain." >&2
  exit 1
fi

build() {
  local sdk="$1" arch="$2" name="$3"
  echo "==> core for $sdk/$arch"
  (cd "$REPO_ROOT" && \
    GOOS=ios GOARCH="$arch" CGO_ENABLED=1 \
    CC="$(xcrun -sdk "$sdk" -f clang)" \
    CGO_CFLAGS="-isysroot $(xcrun -sdk "$sdk" --show-sdk-path) -miphoneos-version-min=16.0" \
    CGO_LDFLAGS="-isysroot $(xcrun -sdk "$sdk" --show-sdk-path)" \
    go build -buildmode=c-archive -tags ios \
      -o "$OUT/libmydouyin_core_$name.a" ./cmd/tvcore)
}

build iphoneos         arm64 device
if [[ "${SKIP_SIMULATOR:-0}" != "1" ]]; then
  build iphonesimulator  arm64 sim_arm64
  build iphonesimulator  amd64 sim_x64

  echo "==> simulator universal library"
  lipo -create \
    "$OUT/libmydouyin_core_sim_arm64.a" \
    "$OUT/libmydouyin_core_sim_x64.a" \
    -output "$OUT/libmydouyin_core_sim.a"
else
  echo "==> skipping simulator core (SKIP_SIMULATOR=1, device-only IPA build)"
fi

# Default library for a local device build.
cp "$OUT/libmydouyin_core_device.a" "$OUT/libmydouyin_core.a"
if [[ -f "$OUT/libmydouyin_core_device.h" ]]; then
  cp "$OUT/libmydouyin_core_device.h" "$OUT/libmydouyin_core.h"
fi

echo "done:"
ls -1 "$OUT"/libmydouyin_core*.a
