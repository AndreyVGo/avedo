// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Desk",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Desk", targets: ["Desk"])
    ],
    dependencies: [
        // Автообновление: Sparkle 2.x встраивается в пакет Avedo.app.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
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
            dependencies: [
                "DeskCore",
                "DeskData",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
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
