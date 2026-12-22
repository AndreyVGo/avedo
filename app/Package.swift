// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Desk",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Desk", targets: ["Desk"])
    ],
    targets: [
        .target(
            name: "DeskCore"
        ),
        .target(
            name: "DeskData",
            dependencies: ["DeskCore"]
        ),
        .executableTarget(
            name: "Desk",
            dependencies: ["DeskCore", "DeskData"],
            path: "Sources/Desk"
        ),
        .testTarget(
            name: "DeskCoreTests",
            dependencies: ["DeskCore"]
        ),
        .testTarget(
            name: "DeskDataTests",
            dependencies: ["DeskCore", "DeskData"]
        ),
        .testTarget(
            name: "DeskTests",
            dependencies: ["Desk"]
        ),
    ]
)
