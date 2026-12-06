// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CursorHalo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "CursorHalo", path: "Sources/CursorHalo")
    ]
)
