// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CursorHalo",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "HaloCore", path: "Sources/HaloCore"),
        .executableTarget(name: "CursorHalo", dependencies: ["HaloCore"], path: "Sources/CursorHalo"),
        .testTarget(name: "HaloCoreTests", dependencies: ["HaloCore"], path: "Tests/HaloCoreTests"),
    ]
)
