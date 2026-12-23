# VipsStitcher

VipsStitcher is a local, offline iPad image stitching app built on SwiftUI and
libvips (through VIPSKit). The final app is intended to stitch PNG images without
scaling or implicit cropping, targeting the iPad mini 6 (A15, 4 GB RAM).

This repository is at **stage 2**: a minimal SwiftUI application plus the
complete dependency and GitHub Actions build chain. No image import, stitching,
preview, progress, or cancellation UI has been implemented yet.

## Current stage status

| Acceptance item | Status |
|---|---|
| Project files generated | **Success** |
| XcodeGen project generation | **Not verified** (requires macOS/Xcode; not run on Android) |
| SPM dependency resolution | **Not verified** |
| iOS arm64 device compile | **Not verified** |
| IPA packaging | **Not verified** |
| iPad mini 6 install | **Not verified** |
| iPad mini 6 launch | **Not verified** |

The workflow performs all of the above on a macOS runner. Its first run has not
yet happened. No build log or binary in this repository is claimed to be a real
CI result.

## Project structure

```text
VipsStitcher/
├── .github/
│   └── workflows/
│       └── ios-build.yml              GitHub Actions: vips build → Xcode build → unsigned IPA
├── Sources/
│   └── VipsStitcher/
│       ├── App/
│       │   └── VipsStitcherApp.swift  @main SwiftUI App
│       ├── Views/
│       │   └── ContentView.swift      Shows "VipsStitcher" and libvips status
│       └── Services/
│           └── VipsRuntime.swift      Calls VIPSImage.initialize() once
├── Supporting/
│   ├── Info.plist                     iPad app bundle metadata (iOS 15+)
│   ├── generate-app-icon.py           Reproducible icon generator (stdlib only)
│   └── Assets.xcassets/
│       └── AppIcon.appiconset/        1024×1024 app icon
├── Dependencies/
│   ├── VIPSKit/                       Vendored upstream VIPSKit at a pinned commit
│   │   ├── Sources/                   Unmodified upstream Swift/C sources
│   │   ├── Package.swift              Points at local ../vips-cocoa
│   │   ├── PATCHES.md                 Exact patch record
│   │   └── LICENSE                    LGPL-2.1
│   └── vips-cocoa/                    Local SPM binary package
│       ├── Package.swift              vips-static → Artifacts/vips.xcframework
│       ├── LICENSE
│       └── Artifacts/                 NOT committed; filled by CI after build
├── LICENSES/
│   ├── README.md                      Component/version/license table + source offer
│   └── *-LICENSE*, *-COPYING* ...     Upstream license texts
├── ci/
│   ├── patch-vips-cocoa.py            Disables FFTW/HEIF, device-only build, removes references
│   └── build-vips-no-fftw.sh          Clones v8.18.0, builds, verifies, installs artifact
├── docs/
│   ├── phase1-technical-verification.md
│   └── phase2-report.md
├── project.yml                        Single XcodeGen project specification
└── README.md
```

There is exactly one Xcode project definition (`project.yml`). It is not
committed as an `.xcodeproj`; `xcodegen generate` creates it in CI. There is no
second SwiftPM app project.

## Dependencies and versions

| Component | Version / pin | Source |
|---|---|---|
| VIPSKit | commit `aa96d5c876e611b820696fdfac542b6735a18a0c` | vendored in `Dependencies/VIPSKit`, LGPL-2.1 |
| vips-cocoa | tag `v8.18.0`, commit `987c467028a20f4813523f6c821a037adc1f8ae0` | cloned in CI, patched, LGPL-2.1 per repo LICENSE |
| libvips | 8.18.0 | built by vips-cocoa, LGPL-2.1-or-later |
| libvips dependencies | libpng 1.6.54, libjpeg-turbo 3.1.3, libwebp 1.6.0, libjxl 0.11.1, libtiff 4.7.1, libexif 0.6.25, glib 2.87.2, etc. | built by vips-cocoa |
| Xcode | 26.6 (Apple system requirements: supports deployment target iOS 15–26.5) | GitHub Actions `macos-26` runner |
| Swift | 6.0 language mode; Xcode 26.6 compiler | app target |
| Deployment target | iOS 15.0 | VIPSKit minimum |
| XcodeGen | 2.49.1 (Homebrew) | CI |
| Runner | `macos-26` (arm64) | GitHub Actions |

### Why VIPSKit is vendored

Upstream VIPSKit has no tags or releases (checked at
`https://github.com/TimOliver/VIPSKit`), and its `Package.swift` depends on the
remote `vips-cocoa` binary release. That remote binary statically contains FFTW
(GPL-2.0-or-later), which this project must exclude. Therefore:

- VIPSKit is vendored at the pinned commit (sources unchanged).
- Its manifest points at local `../vips-cocoa`.
- Local `vips-cocoa` declares the `vips-static` product as a binary target at
  `Artifacts/vips.xcframework`.
- `ci/build-vips-no-fftw.sh` builds that artifact from vips-cocoa v8.18.0 with
  `-Dfftw=disabled` and `-Dheif=disabled`, iOS arm64 device only, and verifies
  (`nm`/`ar`/`lipo`) that no FFTW/HEIF/dav1d code is present.

The app links only the VIPSKit dynamic product. The vips static archive is
linked into VIPSKit, not added to the app a second time.

**Artifact requirement:** because `vips.xcframework` is produced in CI, the
local package cannot resolve until the workflow (or
`ci/build-vips-no-fftw.sh` on a Mac) has created it. This is intentional.

### Simulator limitation

The no-FFTW artifact is intentionally **device-only** (`ios-arm64`). Stage 2
targets iOS device arm64. A simulator slice is not built, so simulator builds
and unit tests are not supported by this exact artifact yet. This does not
affect the device build; do not treat a simulator result as a device result.

## How to trigger the GitHub Actions build

1. Create an empty GitHub repository and upload the contents of this
   `VipsStitcher/` directory to the default branch (for example `main`).
2. Open the repository on GitHub.
3. Go to **Actions** → **iOS Build (unsigned IPA)**.
4. Click **Run workflow**, choose the branch, and confirm.
5. Wait for the single `build` job. It performs, in order:
   - checkout and Xcode 26.6 selection;
   - Homebrew tool installation;
   - building the no-FFTW vips xcframework;
   - `xcodegen generate`;
   - SPM dependency resolution;
   - Release build for `generic/platform=iOS` (arm64 device);
   - binary/framework checks;
   - unsigned IPA packaging;
   - artifact upload.

The workflow is `workflow_dispatch` only, so it does not spend macOS minutes on
every push.

### Notes about build time and quotas

- vips-cocoa compiles libvips and its dependencies from source. The first build
  is expected to be slow; the actual duration has **not** been measured.
- GitHub Actions macOS runner minutes are subject to the account plan and
  repository visibility (public repositories generally get free standard-runner
  minutes; private repositories consume quota at the platform's macOS multiplier).
  Nothing here promises unlimited free minutes.
- If Xcode 26.6 is removed from the `macos-26` image in the future, the
  "Select Xcode 26.6" step fails loudly. Update `XCODE_APP` and the workflow
  after checking the runner image's installed Xcode list.

## Downloading the IPA

After a successful run:

1. Open the completed workflow run.
2. Scroll to **Artifacts**.
3. Download **`VipsStitcher-unsigned-ipa`**. It contains the IPA named like
   `VipsStitcher-0.2.0-unsigned.ipa`.
4. Download **`build-logs`** if you need the full vips/Xcode logs for
   troubleshooting. Logs are also uploaded when the job fails.

The IPA is **unsigned**. It is produced with
`CODE_SIGNING_ALLOWED=NO`, has no provisioning profile, and contains no
`embedded.mobileprovision`. The workflow verifies:

- `Payload/VipsStitcher.app/VipsStitcher` exists;
- `Payload/VipsStitcher.app/Frameworks/VIPSKit.framework/VIPSKit` exists;
- exactly one embedded framework (`VIPSKit.framework`), no `vips.framework`;
- the app binary and VIPSKit framework are arm64;
- minimum OS is 15.x;
- the app links `@rpath/VIPSKit.framework/VIPSKit` and no separate libvips;
- built VIPSKit contains no `fftw_`, `heif_context_alloc`, or `dav1d_` symbols.

## Install with SideStore

1. Transfer `VipsStitcher-0.2.0-unsigned.ipa` to the iPad (AirDrop, Files, cloud
   drive, or a local web server).
2. Open SideStore → **My Apps** / **Add** and select the IPA.
3. SideStore re-signs the IPA with the user's Apple ID/free developer account.
   A paid Apple Developer account is not required by this project, but SideStore
   itself needs a working signing setup.
4. Install and launch. The app should show `VipsStitcher` and a status line
   `libvips 已初始化` (or an explicit initialization error).

This flow has **not** been executed or verified on an iPad mini 6 yet. A
successful IPA upload does not mean the app was installed or launched.

## What stage 2 has and has not verified

Verified in this stage (file/static checks on the Android DSH host):

- Project directory, manifest, Info.plist, app icon, license files, scripts, and
  workflow are generated.
- `Info.plist` parses as a valid plist and has `CFBundleIdentifier` wired to
  `$(PRODUCT_BUNDLE_IDENTIFIER)`.
- `ci/patch-vips-cocoa.py` successfully patches a real vips-cocoa v8.18.0
  checkout; patched shell scripts pass `bash -n`; FFTW/HEIF/dav1d references are
  removed from the build/merge lists and the libvips build uses
  `-Dfftw=disabled`/`-Dheif=disabled`.
- The workflow is syntactically parsed (YAML) before delivery.
- VIPSKit source at the pinned commit is the real library (not a stub); the app
  calls `VIPSImage.initialize()`.

Not verified in this stage:

- `xcodegen generate` on macOS.
- SwiftPM resolution of the vendored VIPSKit + local vips-cocoa binary package.
- Building the no-FFTW `vips.xcframework` on the runner (the actual compile may
  reveal missing assumptions in the patch; this is the main risk).
- iOS arm64 device compile of app + VIPSKit.
- Dynamic framework embedding/signing behavior (build is unsigned).
- IPA structure from an actual run.
- SideStore re-signing, installation, and launch.
- Any image stitching behavior or performance (not implemented yet).

## Stage 2 scope boundary

Not implemented intentionally: file import/export, image ordering, PNG stitching
engine, grid/overlap UI, preview, progress reporting, cancellation UI, cache
management, and the full VipsStitcher interface. The current screen only proves
that the app launches and can initialize libvips.

## Related documents

- [Stage 1 technical verification](docs/phase1-technical-verification.md)
- [Stage 2 delivery report](docs/phase2-report.md)
- [Third-party licenses and source offer](LICENSES/README.md)
- [VIPSKit patch record](Dependencies/VIPSKit/PATCHES.md)
