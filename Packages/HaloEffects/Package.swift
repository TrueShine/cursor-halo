// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HaloEffects",
    platforms: [.macOS(.v14)],
    products: [.library(name: "HaloEffects", targets: ["HaloEffects"])],
    targets: [
        .target(name: "HaloEffects"),
        .testTarget(name: "HaloEffectsTests", dependencies: ["HaloEffects"]),
    ]
)
