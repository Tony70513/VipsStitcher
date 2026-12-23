// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VIPSKit",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(name: "VIPSKit", type: .dynamic, targets: ["VIPSKit"]),
    ],
    dependencies: [
        .package(path: "../vips-cocoa"),
    ],
    targets: [
        // C shim for variadic vips functions (Swift cannot call variadic C functions)
        .target(
            name: "CVIPS",
            dependencies: [
                .product(name: "vips-static", package: "vips-cocoa"),
            ],
            path: "Sources/Internal",
            publicHeadersPath: "include",
            cSettings: [
                .define("HAVE_CONFIG_H", to: "1"),
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("iconv"),
                .linkedLibrary("resolv"),
                .linkedLibrary("c++"),
            ]
        ),

        // Swift wrapper — public API
        .target(
            name: "VIPSKit",
            dependencies: ["CVIPS"],
            path: "Sources",
            exclude: ["Internal"],
            swiftSettings: [
                .enableUpcomingFeature("AccessLevelOnImport"),
            ]
        ),

    ]
)
