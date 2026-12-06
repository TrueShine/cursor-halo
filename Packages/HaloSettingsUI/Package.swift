// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "HaloSettingsUI",
    platforms: [.macOS(.v14)],
    products: [.library(name: "HaloSettingsUI", targets: ["HaloSettingsUI"])],
    dependencies: [.package(path: "../HaloSettings"), .package(path: "../HaloEffects")],
    targets: [
        .target(
            name: "HaloSettingsUI",
            dependencies: [
                .product(name: "HaloSettings", package: "HaloSettings"),
                .product(name: "HaloEffects", package: "HaloEffects"),
            ]
        ),
        .testTarget(
            name: "HaloSettingsUITests",
            dependencies: ["HaloSettingsUI", .product(name: "HaloSettings", package: "HaloSettings")]
        ),
    ]
)
