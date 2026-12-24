
#!/bin/bash
# Build a device-only iOS arm64 static vips.xcframework.
# Pinned: vips-cocoa v8.18.0
# Disabled: FFTW, HEIF/AVIF, dav1d
#
# Usage:
# ci/build-vips-no-fftw.sh <vips-cocoa-work-dir> [destination-xcframework]

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${1:?Usage: build-vips-no-fftw.sh <vips-cocoa-work-dir> [destination]}"
DEST="${2:-$ROOT/Dependencies/vips-cocoa/Artifacts/vips.xcframework}"

VIPS_COCOA_TAG="v8.18.0"
VIPS_COCOA_COMMIT="987c467028a20f4813523f6c821a037adc1f8ae0"

BUILD_DIR="$SRC/build"
MESON_BUILD_DIR="$BUILD_DIR/output/libvips/ios"
STAGING_DIR="$BUILD_DIR/staging"

echo "=================================================="
echo "Building libvips for iOS arm64"
echo "FFTW: disabled"
echo "HEIF/AVIF: disabled"
echo "dav1d: excluded"
echo "=================================================="

# --------------------------------------------------
# 1. Obtain and verify pinned upstream source
# --------------------------------------------------

if [ ! -d "$SRC/.git" ]; then
    rm -rf "$SRC"

    git clone \
        --depth 1 \
        --branch "$VIPS_COCOA_TAG" \
        https://github.com/TimOliver/vips-cocoa.git \
        "$SRC"
fi

ACTUAL="$(git -C "$SRC" rev-parse HEAD)"

if [ "$ACTUAL" != "$VIPS_COCOA_COMMIT" ]; then
    echo "ERROR: Unexpected vips-cocoa commit: $ACTUAL" >&2
    echo "Expected: $VIPS_COCOA_COMMIT" >&2
    exit 1
fi

echo "Verified upstream commit: $ACTUAL"

# --------------------------------------------------
# 2. Apply the no-FFTW/no-HEIF patch
# --------------------------------------------------

PATCH_MARKER="$SRC/Scripts/.no-fftw-patched"

if [ ! -f "$PATCH_MARKER" ]; then
    python3 "$ROOT/ci/patch-vips-cocoa.py" "$SRC"
    touch "$PATCH_MARKER"
fi

BUILD_SCRIPT="$SRC/Scripts/build-libvips.sh"

if [ ! -f "$BUILD_SCRIPT" ]; then
    echo "ERROR: build-libvips.sh not found" >&2
    exit 1
fi

# Verify that both Meson options are explicitly disabled.
if grep -Eq -- '-D(fftw|heif)=enabled' "$BUILD_SCRIPT"; then
    echo "ERROR: FFTW or HEIF is still enabled." >&2
    exit 1
fi

for option in fftw heif; do
    if ! grep -Fq -- "-D${option}=disabled" "$BUILD_SCRIPT"; then
        echo "ERROR: Missing -D${option}=disabled" >&2
        exit 1
    fi
done

# Verify that the forbidden dependency paths are not referenced
# by the libvips build script.
for dependency in fftw_dir libheif_dir dav1d_dir; do
    if grep -Fq "\${${dependency}}" "$BUILD_SCRIPT"; then
        echo "ERROR: Forbidden dependency reference remains: $dependency" >&2
        exit 1
    fi
done

echo "Patch verification passed."

# --------------------------------------------------
# 3. Clean previous build artifacts
# --------------------------------------------------

echo "== Cleaning previous build artifacts =="

(
    cd "$SRC"
    ./build.sh --clean --platform ios --static-only
)

# --------------------------------------------------
# 4. Verify actual Meson configuration
# --------------------------------------------------

echo "== Verifying Meson configuration =="

if [ ! -d "$MESON_BUILD_DIR" ]; then
    echo "ERROR: Meson build directory not found: $MESON_BUILD_DIR" >&2
    exit 1
fi

python3 - "$MESON_BUILD_DIR" <<'PY'
import json
import subprocess
import sys

build_dir = sys.argv[1]

result = subprocess.run(
    ["meson", "introspect", "--buildoptions", build_dir],
    check=True,
    capture_output=True,
    text=True,
)

options = json.loads(result.stdout)
values = {
    item["name"]: item.get("value")
    for item in options
}

for name in ("fftw", "heif"):
    value = values.get(name)

    if value != "disabled":
        raise SystemExit(
            f"ERROR: Meson option {name} is {value!r}, expected 'disabled'"
        )

    print(f"PASS: Meson {name} = disabled")

PY

# --------------------------------------------------
# 5. Locate the generated XCFramework
# --------------------------------------------------

XCF="$SRC/build/xcframeworks/ios/static/vips.xcframework"
LIB="$XCF/ios-arm64/libvips.a"

if [ ! -d "$XCF" ]; then
    echo "ERROR: XCFramework not found: $XCF" >&2
    exit 1
fi

if [ ! -f "$LIB" ]; then
    echo "ERROR: libvips.a not found: $LIB" >&2
    exit 1
fi

# --------------------------------------------------
# 6. Verify XCFramework contains only iOS arm64
# --------------------------------------------------

echo "== Verifying XCFramework slices =="

SLICE_LIST="$(find "$XCF" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort)"

if [ "$SLICE_LIST" != "ios-arm64" ]; then
    echo "ERROR: Unexpected XCFramework slices:" >&2
    echo "$SLICE_LIST" >&2
    exit 1
fi

ARCHS="$(lipo -archs "$LIB")"

if [ "$ARCHS" != "arm64" ]; then
    echo "ERROR: Unexpected architecture: $ARCHS" >&2
    exit 1
fi

echo "PASS: XCFramework contains only ios-arm64"
echo "PASS: libvips.a architecture is arm64"

# --------------------------------------------------
# 7. Verify actual binary symbols
# --------------------------------------------------

echo "== Verifying forbidden symbols =="

DEFINED_SYMBOLS="$BUILD_DIR/nm-libvips-defined.txt"
UNDEFINED_SYMBOLS="$BUILD_DIR/nm-libvips-undefined.txt"

nm -gU "$LIB" > "$DEFINED_SYMBOLS"
nm -u "$LIB" > "$UNDEFINED_SYMBOLS"

forbidden_pattern='(^|[^[:alnum:]])_?(fftw_|heif_|dav1d_)'

if grep -Eiq "$forbidden_pattern" \
    "$DEFINED_SYMBOLS" "$UNDEFINED_SYMBOLS"; then

    echo "ERROR: Forbidden symbols found in libvips.a" >&2

    grep -Ein "$forbidden_pattern" \
        "$DEFINED_SYMBOLS" "$UNDEFINED_SYMBOLS" >&2 || true

    exit 1
fi

echo "PASS: No forbidden FFTW/HEIF/dav1d symbols detected."

# --------------------------------------------------
# 8. Verify forbidden dependencies were not staged
# --------------------------------------------------

echo "== Verifying dependency staging =="

for dependency in fftw libheif dav1d; do
    if [ -e "$STAGING_DIR/$dependency" ]; then
        echo "ERROR: Forbidden dependency was staged: $dependency" >&2
        find "$STAGING_DIR/$dependency" -maxdepth 3 -print >&2 || true
        exit 1
    fi
done

echo "PASS: No FFTW, libheif or dav1d staging directories."

# --------------------------------------------------
# 9. Verify framework metadata
# --------------------------------------------------

echo "== Verifying framework metadata =="

if [ ! -f "$XCF/Info.plist" ]; then
    echo "ERROR: XCFramework Info.plist missing" >&2
    exit 1
fi

plutil -lint "$XCF/Info.plist"
plutil -p "$XCF/Info.plist"

# --------------------------------------------------
# 10. Export verified XCFramework
# --------------------------------------------------

echo "== Exporting XCFramework =="

mkdir -p "$(dirname "$DEST")"

rm -rf "$DEST"
cp -R "$XCF" "$DEST"

if [ ! -f "$DEST/ios-arm64/libvips.a" ]; then
    echo "ERROR: Export verification failed." >&2
    exit 1
fi

echo "=================================================="
echo "[SUCCESS] Build and verification completed"
echo "=================================================="
echo "Artifact: $DEST"

du -sh "$DEST"
