# Third-party licenses and source offer

This directory is part of the VipsStitcher source repository. It lists the
components that end up inside the app (or are used to build it) and records how
to obtain their source. It is not a substitute for legal review.

## What is linked into the app

The dependency chain is:

```
VipsStitcher.app
  └── Frameworks/VIPSKit.framework        (dynamic, LGPL-2.1)
        └── libvips.a + dependency .a     (statically linked into VIPSKit)
              └── libpng / libjpeg / ...  (static)
```

`vips.xcframework` is **not** embedded as a second framework and no separate
`libvips.dylib` is linked.

## Exclusion of FFTW, HEIF and dav1d

The upstream `vips-cocoa` v8.18.0 build enables `fftw`, `heif` and `dav1d`.
That published binary statically contains FFTW (GPL-2.0-or-later), which is why
this project builds its own vips binary instead of using the upstream
`vips-static.zip`.

`ci/patch-vips-cocoa.py` modifies the build so that:

- `-Dfftw=disabled` and `-Dheif=disabled`;
- `fftw`, `dav1d` and `libheif` are removed from the build order and from the
  static archive merge;
- `ci/build-vips-no-fftw.sh` asserts that the resulting `libvips.a` contains no
  `fftw_`, `heif_context_alloc` or `dav1d_` symbols.

Therefore FFTW (GPL) and HEIF/AVIF (libheif LGPL-3.0) are not in the final app.
HEIF/AVIF input is a feature that is compiled out of this build; VipsStitcher's
scope only requires PNG input and PNG output.

## Components included in the built vips binary

Versions are the ones pinned in `vips-cocoa` v8.18.0 `Scripts/env.sh`.

| Component | Version | License | License file |
|---|---:|---|---|
| libvips | 8.18.0 | LGPL-2.1-or-later | [libvips-LICENSE.txt](libvips-LICENSE.txt) |
| VIPSKit | commit `aa96d5c876e611b820696fdfac542b6735a18a0c` | LGPL-2.1 (per upstream README/LICENSE) | [LGPL-2.1.txt](LGPL-2.1.txt) |
| vips-cocoa build system | v8.18.0 (`987c467028a20f4813523f6c821a037adc1f8ae0`) | README says MIT; repository LICENSE is LGPL-2.1 | [vips-cocoa-LICENSE.txt](vips-cocoa-LICENSE.txt) |
| expat | 2.7.4 | MIT | [expat-COPYING.txt](expat-COPYING.txt) |
| libffi | 3.5.2 | MIT | [libffi-LICENSE.txt](libffi-LICENSE.txt) |
| pcre2 | 10.47 | BSD-3-Clause (PCRE2) | [pcre2-LICENCE.md](pcre2-LICENCE.md) |
| libjpeg-turbo | 3.1.3 | BSD-3-Clause / IJG / zlib-style | [libjpeg-turbo-LICENSE.md](libjpeg-turbo-LICENSE.md) |
| libpng | 1.6.54 | libpng-2.0 | [libpng-LICENSE.txt](libpng-LICENSE.txt) |
| brotli | 1.2.0 | MIT | [brotli-LICENSE.txt](brotli-LICENSE.txt) |
| highway | 1.3.0 | Apache-2.0 | [highway-LICENSE.txt](highway-LICENSE.txt) |
| lcms2 | 2.18 | MIT | [lcms2-LICENSE.txt](lcms2-LICENSE.txt) |
| libexif | 0.6.25 | LGPL-2.1-or-later | [libexif-COPYING.txt](libexif-COPYING.txt) |
| glib | 2.87.2 | LGPL-2.1-or-later | [glib-COPYING.txt](glib-COPYING.txt) |
| libwebp | 1.6.0 | BSD-3-Clause | [libwebp-COPYING.txt](libwebp-COPYING.txt) |
| libtiff | 4.7.1 | libtiff / BSD-like | [libtiff-LICENSE.md](libtiff-LICENSE.md) |
| libjxl | 0.11.1 | BSD-3-Clause | [libjxl-LICENSE.txt](libjxl-LICENSE.txt) |
| zlib (system) | system (SDK) | zlib | [zlib-README.txt](zlib-README.txt) |

Not included in the app (compiled out or not built):

- FFTW 3.3.10 — GPL-2.0-or-later
- libheif 1.21.2 — LGPL-3.0
- dav1d 1.5.3 — BSD-2-Clause

## LGPL-2.1 obligations (libvips, VIPSKit, libexif, glib)

- The app links `VIPSKit.framework` **dynamically**. libvips and its static
  dependencies are inside that dynamic framework; no libvips code is statically
  linked into the app executable.
- The app does not ship a second copy of libvips or `vips.framework`.
- The LGPL-2.1 text is in [LGPL-2.1.txt](LGPL-2.1.txt). The LGPL-2.1 sources and
  licenses of libexif and glib are included in this directory.
- Corresponding source:
  - VIPSKit: https://github.com/TimOliver/VIPSKit at commit
    `aa96d5c876e611b820696fdfac542b6735a18a0c` (vendored under `Dependencies/VIPSKit`;
    local modifications are recorded in `Dependencies/VIPSKit/PATCHES.md`).
  - libvips: https://github.com/libvips/libvips/tree/v8.18.0
  - vips-cocoa build scripts: https://github.com/TimOliver/vips-cocoa/tree/v8.18.0
    (device-only/no-FFTW/no-HEIF changes are in `ci/patch-vips-cocoa.py`).
  - All other dependency sources are listed in the table above.

### How to relink or replace the LGPL library

The project is built entirely from source through GitHub Actions. To replace
`VIPSKit.framework`:

1. Fork this repository.
2. Modify `Dependencies/VIPSKit` (or replace it with a compatible build).
3. Run the `iOS Build (unsigned IPA)` workflow.
4. Install the resulting unsigned IPA with SideStore, which re-signs the app on
   the device.

Because VIPSKit is a dynamic framework embedded at
`VipsStitcher.app/Frameworks/VIPSKit.framework`, a modified framework can be
substituted without changing the app binary. The project does not add DRM,
anti-tamper, or other restrictions that would prevent this.

## App code license

No license has been chosen for the VipsStitcher app source yet. This is an open
decision (see `README.md` and the stage 1 report). Before publishing an IPA,
pick a license compatible with the LGPL-2.1 dynamic-framework approach and add it
to the repository root. This file does not silently switch the project to
another license.

## Build tool licenses

Homebrew-installed tools (XcodeGen, meson, ninja, cmake, nasm, pkg-config, glib)
are build-time tools and are not bundled in the IPA; their own licenses apply to
their use on the runner.
