// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiskLens",
    defaultLocalization: "pt-BR",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "DiskLensCore"),
        .executableTarget(name: "DiskLens", dependencies: ["DiskLensCore"]),
        .testTarget(name: "DiskLensCoreTests", dependencies: ["DiskLensCore"]),
    ],
    swiftLanguageModes: [.v5]
)
