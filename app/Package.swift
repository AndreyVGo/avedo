// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Avedo",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Avedo", targets: ["Avedo"])
    ],
    dependencies: [
        // Автообновление: Sparkle 2.x встраивается в пакет Avedo.app.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(
            name: "AvedoCore"
        ),
        .target(
            name: "AvedoData",
            dependencies: ["AvedoCore"]
        ),
        .executableTarget(
            name: "Avedo",
            dependencies: [
                "AvedoCore",
                "AvedoData",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/Avedo"
        ),
        .testTarget(
            name: "AvedoCoreTests",
            dependencies: ["AvedoCore"]
        ),
        .testTarget(
            name: "AvedoDataTests",
            dependencies: ["AvedoCore", "AvedoData"]
        ),
        .testTarget(
            name: "AvedoTests",
            dependencies: ["Avedo"]
        ),
    ]
)
