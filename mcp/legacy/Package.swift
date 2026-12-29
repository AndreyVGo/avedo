// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "avedo-mcp-legacy",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "avedo-mcp-legacy", targets: ["avedo-mcp-legacy"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "0.12.1"),
        .package(path: "../shared"),
    ],
    targets: [
        .executableTarget(
            name: "avedo-mcp-legacy",
            dependencies: [
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "AvedoMCPShared", package: "shared"),
            ],
            path: "Sources/avedo-mcp-legacy"
        )
    ]
)
