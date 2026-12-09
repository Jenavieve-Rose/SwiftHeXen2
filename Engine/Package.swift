// swift-tools-version: 6.4
// SPDX-License-Identifier: GPL-2.0-or-later
import PackageDescription

/// Settings every SwiftHeXen2 module compiles with. Strictness is a project rule, not a per-target choice.
let strictSwiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "SwiftHeXen2Engine",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "HexenFoundation", targets: ["HexenFoundation"]),
        .library(name: "HexenCommands", targets: ["HexenCommands"]),
        .library(name: "HexenHost", targets: ["HexenHost"]),
        .library(name: "HexenAssets", targets: ["HexenAssets"]),
        .library(name: "HexenVM", targets: ["HexenVM"]),
        .library(name: "HexenClient", targets: ["HexenClient"]),
        .library(name: "HexenServer", targets: ["HexenServer"]),
        .library(name: "HexenNetworking", targets: ["HexenNetworking"]),
        .library(name: "HexenSoftwareRenderer", targets: ["HexenSoftwareRenderer"]),
        .library(name: "HexenMetalRenderer", targets: ["HexenMetalRenderer"]),
        .executable(name: "hexentool", targets: ["hexentool"]),
        // Test-only: lets the app test target share retail-data discovery and tags.
        .library(name: "HexenTestSupport", targets: ["HexenTestSupport"]),
    ],
    targets: [
        .target(name: "HexenFoundation", swiftSettings: strictSwiftSettings),
        .target(
            name: "HexenCommands",
            dependencies: ["HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenHost",
            dependencies: [
                "HexenClient", "HexenServer", "HexenNetworking", "HexenVM", "HexenAssets", "HexenCommands",
                "HexenFoundation",
            ],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenAssets",
            dependencies: ["HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenVM",
            dependencies: ["HexenAssets", "HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenClient",
            dependencies: ["HexenAssets", "HexenCommands", "HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenServer",
            dependencies: ["HexenVM", "HexenAssets", "HexenCommands", "HexenNetworking", "HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenNetworking",
            dependencies: ["HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenSoftwareRenderer",
            dependencies: ["HexenClient", "HexenAssets", "HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "HexenMetalRenderer",
            dependencies: ["HexenSoftwareRenderer", "HexenClient", "HexenAssets", "HexenFoundation"],
            swiftSettings: strictSwiftSettings
        ),
        .executableTarget(
            name: "hexentool",
            dependencies: [
                "HexenSoftwareRenderer", "HexenMetalRenderer", "HexenClient", "HexenHost", "HexenVM", "HexenAssets",
                "HexenFoundation",
            ],
            swiftSettings: strictSwiftSettings
        ),

        .target(
            name: "HexenTestSupport",
            dependencies: ["HexenFoundation"],
            path: "Tests/HexenTestSupport",
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenTestSupportTests",
            dependencies: ["HexenTestSupport"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenFoundationTests",
            dependencies: ["HexenFoundation", "HexenTestSupport"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenCommandsTests",
            dependencies: ["HexenCommands", "HexenFoundation", "HexenTestSupport"],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenHostTests",
            dependencies: [
                "HexenHost", "HexenServer", "HexenClient", "HexenNetworking", "HexenVM", "HexenAssets",
                "HexenCommands", "HexenFoundation", "HexenTestSupport",
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenAssetsTests",
            dependencies: ["HexenAssets", "HexenFoundation", "HexenTestSupport"],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenVMTests",
            dependencies: ["HexenVM", "HexenAssets", "HexenFoundation", "HexenTestSupport"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenClientTests",
            dependencies: ["HexenClient", "HexenAssets", "HexenFoundation", "HexenHost", "HexenTestSupport"],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenServerTests",
            dependencies: [
                "HexenServer", "HexenNetworking", "HexenVM", "HexenAssets", "HexenFoundation", "HexenTestSupport",
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenNetworkingTests",
            dependencies: ["HexenNetworking", "HexenFoundation", "HexenTestSupport"],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenSoftwareRendererTests",
            dependencies: [
                "HexenSoftwareRenderer", "HexenClient", "HexenAssets", "HexenFoundation", "HexenHost",
                "HexenTestSupport",
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "HexenMetalRendererTests",
            dependencies: [
                "HexenMetalRenderer", "HexenSoftwareRenderer", "HexenClient", "HexenAssets", "HexenFoundation",
                "HexenHost", "HexenTestSupport",
            ],
            swiftSettings: strictSwiftSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
