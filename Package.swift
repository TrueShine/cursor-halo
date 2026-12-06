// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CursorHalo",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "Packages/HaloEffects"),
        .package(path: "Packages/HaloSettings"),
        .package(path: "Packages/HaloSettingsUI"),
    ],
    targets: [
        .target(name: "HaloCore", dependencies: [
            .product(name: "HaloEffects", package: "HaloEffects"),
            .product(name: "HaloSettings", package: "HaloSettings"),
        ], path: "Sources/HaloCore"),
        .executableTarget(name: "CursorHalo", dependencies: [
            "HaloCore",
            .product(name: "HaloEffects", package: "HaloEffects"),
            .product(name: "HaloSettings", package: "HaloSettings"),
            .product(name: "HaloSettingsUI", package: "HaloSettingsUI"),
        ], path: "Sources/CursorHalo"),
        .testTarget(name: "HaloCoreTests", dependencies: [
            "HaloCore",
            .product(name: "HaloEffects", package: "HaloEffects"),
            .product(name: "HaloSettings", package: "HaloSettings"),
            .product(name: "HaloSettingsUI", package: "HaloSettingsUI"),
        ], path: "Tests/HaloCoreTests"),
    ]
)
