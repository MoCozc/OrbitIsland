// swift-tools-version: 5.10
import PackageDescription

// Root Swift package exposing OrbitIsland's macOS Core & MacSupport libraries.
// The shipping macOS app bundle target lives in native/Package.swift.
let zstd = Target.target(
    name: "CZstd",
    path: "native/Sources/CZstd",
    exclude: ["README.md", "LICENSE"],
    cSettings: [
        .define("ZSTD_DISABLE_ASM"),
        .define("ZSTD_LEGACY_SUPPORT", to: "0"),
        .define("ZSTD_NO_TRACE")
    ]
)
let gzip = Target.target(
    name: "CGzip",
    path: "native/Sources/CGzip",
    exclude: ["README.md", "provenance.json", "vendor/LICENSE"],
    cSettings: [
        .define("Z_PREFIX"),
        .define("Z_SOLO")
    ]
)

let package = Package(
    name: "OrbitIsland",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PacerCore", targets: ["PacerCore"]),
        .library(name: "PacerMacSupport", targets: ["PacerMacSupport"])
    ],
    targets: [
        zstd,
        gzip,
        .target(
            name: "PacerCore",
            dependencies: ["CZstd", "CGzip"],
            path: "native/Sources/PacerCore",
            resources: [.process("Resources")],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "PacerMacSupport",
            dependencies: ["PacerCore"],
            path: "native/Sources/PacerMacSupport"
        ),
        .target(
            name: "PacerTestSupport",
            path: "native/Tests/PacerTestSupport"
        ),
        .testTarget(
            name: "PacerCoreTests",
            dependencies: ["PacerCore", "PacerMacSupport", "PacerTestSupport"],
            path: "native/Tests/PacerCoreTests",
            resources: [.copy("CodexHookFixtures")]
        ),
        .testTarget(
            name: "PacerMacSupportTests",
            dependencies: ["PacerCore", "PacerMacSupport", "PacerTestSupport"],
            path: "native/Tests/PacerMacSupportTests"
        )
    ]
)
