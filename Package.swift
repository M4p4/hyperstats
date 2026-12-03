// swift-tools-version:5.9
// Optional: lets editors (SourceKit-LSP) and `swift build` understand the project.
// The supported way to build the app bundle is Scripts/build-app.sh.
import PackageDescription

let package = Package(
    name: "HyperStats",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "HyperStats", path: "Sources/HyperStats")
    ]
)
