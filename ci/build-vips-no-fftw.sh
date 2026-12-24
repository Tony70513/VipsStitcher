#!/bin/bash
# Build a device-only (iOS arm64) static vips.xcframework from vips-cocoa v8.18.0
# with FFTW and HEIF/AVIF disabled, then prove the forbidden code is absent.
#
# Usage: ci/build-vips-no-fftw.sh <vips-cocoa-work-dir> [destination-xcframework]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:?usage: build-vips-no-fftw.sh <vips-cocoa-work-dir> [destination]}"
DEST="${2:-$ROOT/Dependencies/vips-cocoa/Artifacts/vips.xcframework}"

VIPS_COCOA_TAG="v8.18.0"
VIPS_COCOA_COMMIT="987c467028a20f4813523f6c821a037adc1f8ae0"

if [ ! -d "$SRC/.git" ]; then
  rm -rf "$SRC"
  git clone --depth 1 --branch "$VIPS_COCOA_TAG" \
    https://github.com/TimOliver/vips-cocoa.git "$SRC"
fi

ACTUAL="$(git -C "$SRC" rev-parse HEAD)"
if [ "$ACTUAL" != "$VIPS_COCOA_COMMIT" ]; then
  echo "ERROR: vips-cocoa is at $ACTUAL, expected $VIPS_COCOA_COMMIT" >&2
  exit 1
fi

if [ ! -f "$SRC/Scripts/.no-fftw-patched" ]; then
  python3 "$ROOT/ci/patch-vips-cocoa.py" "$SRC"
  touch "$SRC/Scripts/.no-fftw-patched"
fi

# Fail fast if the patch did not take effect.
if grep -Rqs -- '-Dfftw=enabled' "$SRC/Scripts/build-libvips.sh"; then
  echo "ERROR: FFTW is still enabled in build-libvips.sh" >&2
  exit 1
fi

echo "== Building vips (iOS arm64 only, FFTW/HEIF disabled) =="
(
  cd "$SRC"
  ./build.sh --platform ios --static-only
)

XCF="$SRC/build/xcframeworks/ios/static/vips.xcframework"
LIB="$XCF/ios-arm64/libvips.a"

if [ ! -d "$XCF/ios-arm64" ] || [ ! -f "$LIB" ]; then
  echo "ERROR: expected device-only static xcframework not found at $XCF" >&2
  find "$SRC/build/xcframeworks" -type d 2>/dev/null || true
  exit 1
fi

echo "== Verifying binary =="
lipo -info "$LIB"
nm -gU "$LIB" > "$SRC/build/nm-libvips.txt"

for forbidden in 'fftw_' 'heif_context_alloc' 'dav1d_'; do
  if grep -q "$forbidden" "$SRC/build/nm-libvips.txt"; then
    echo "ERROR: forbidden symbol matching '$forbidden' found in libvips.a" >&2
    exit 1
  fi
done

# Object filenames are not proof of linked functionality.
# Verify actual defined and unresolved symbols instead.
nm -gU "$LIB" > "$SRC/build/nm-libvips-defined.txt"
nm -u "$LIB" > "$SRC/build/nm-libvips-undefined.txt"

for forbidden in 'fftw_' 'heif_' 'dav1d_'; do
  if grep -Eiq "_?${forbidden}" \
    "$SRC/build/nm-libvips-defined.txt" \
    "$SRC/build/nm-libvips-undefined.txt"; then
    echo "ERROR: forbidden symbol matching '$forbidden' found in libvips.a" >&2
    grep -Ein "_?${forbidden}" \
      "$SRC/build/nm-libvips-defined.txt" \
      "$SRC/build/nm-libvips-undefined.txt" >&2 || true
    exit 1
  fi
done

if [ -d "$SRC/build/staging/fftw" ] || [ -d "$SRC/build/staging/libheif" ] || [ -d "$SRC/build/staging/dav1d" ]; then
  echo "ERROR: forbidden library was built into staging" >&2
  exit 1
fi

plutil -p "$XCF/Info.plist"

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
cp -R "$XCF" "$DEST"

echo "== Done =="
echo "Artifact: $DEST"
du -sh "$DEST"
