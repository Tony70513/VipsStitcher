# Vendored VIPSKit patch record

- Upstream: https://github.com/TimOliver/VIPSKit
- Pinned commit: `aa96d5c876e611b820696fdfac542b6735a18a0c` (2026-02-15)
- License: LGPL-2.1 (package includes the upstream `LICENSE` file)
- Upstream tarball: `https://codeload.github.com/TimOliver/VIPSKit/tar.gz/aa96d5c876e611b820696fdfac542b6735a18a0c`

## Changes made to `Package.swift`

1. Replaced the remote `vips-cocoa` dependency

   ```swift
   .package(url: "https://github.com/TimOliver/vips-cocoa.git", from: "8.18.0")
   ```

   with the local package

   ```swift
   .package(path: "../vips-cocoa")
   ```

   `Dependencies/vips-cocoa` declares the same `vips-static` product, but points at
   the project's device-only, no-FFTW static xcframework produced in CI.

2. Restricted `platforms` to `.iOS(.v15)`, matching the device-only vips binary
   (no macOS/visionOS/Catalyst slices are built).

3. Removed the upstream `VIPSKitTests` test target from the manifest, because the
   `Tests/` directory is not vendored. No library sources were changed.

## What is not changed

- `Sources/` is byte-for-byte upstream at the pinned commit.
- The public Swift API, including the `VIPSKit` dynamic library product, is unchanged.
- `README.md` and `LICENSE` are upstream copies.

## Known feature impact

The project's vips binary is built with `-Dfftw=disabled` and `-Dheif=disabled`.
Therefore VIPSKit's HEIF/AVIF loader paths are unavailable at runtime; the app only
needs PNG input and PNG output for the current scope. FFT/FFTW operations are also
unavailable (VIPSKit does not wrap them).
