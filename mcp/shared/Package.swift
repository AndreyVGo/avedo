// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "shared",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AvedoMCPShared", targets: ["AvedoMCPShared"])
    ],
    targets: [
        .target(name: "AvedoMCPShared", path: "Sources/AvedoMCPShared"),
        .testTarget(
            name: "AvedoMCPSharedTests",
            dependencies: ["AvedoMCPShared"],
            path: "Tests/AvedoMCPSharedTests"
        ),
    ]
)
