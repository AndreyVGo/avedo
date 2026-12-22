// swift-tools-version: 6.0
import PackageDescription

let swiftSettings: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Desk",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Desk", targets: ["Desk"])
    ],
    targets: [
        .target(
            name: "DeskCore",
            swiftSettings: swiftSettings
        ),
        .target(
            name: "DeskData",
            dependencies: ["DeskCore"],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "Desk",
            dependencies: ["DeskCore", "DeskData"],
            path: "Sources/Desk",
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "DeskCoreTests",
            dependencies: ["DeskCore"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "DeskDataTests",
            dependencies: ["DeskCore", "DeskData"],
            swiftSettings: swiftSettings
        ),
    ]
)
