// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "HaloSettings",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HaloSettings",
            targets: ["HaloSettings"]
        )
    ],
    targets: [
        .target(
            name: "HaloSettings",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon")
            ]
        ),
        .testTarget(
            name: "HaloSettingsTests",
            dependencies: ["HaloSettings"]
        )
    ]
)
