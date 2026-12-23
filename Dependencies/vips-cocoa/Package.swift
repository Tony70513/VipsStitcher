// swift-tools-version: 5.9
import PackageDescription

// Local binary package replacing TimOliver/vips-cocoa for this project.
//
// `Artifacts/vips.xcframework` is NOT committed. It is produced by
// `ci/build-vips-no-fftw.sh` on a macOS runner (or a Mac) from vips-cocoa
// v8.18.0 with FFTW and HEIF/AVIF disabled, containing only an iOS arm64
// device slice. See LICENSES/README.md and README.md.
let package = Package(
    name: "vips-cocoa",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(name: "vips-static", targets: ["vips-static"]),
    ],
    targets: [
        .binaryTarget(
            name: "vips-static",
            path: "Artifacts/vips.xcframework"
        ),
    ]
)
