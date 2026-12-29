// swift-tools-version:6.2.3
import PackageDescription

let package = Package(
    name: "avedo-mcp-modern",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "avedo-mcp", targets: ["avedo-mcp"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", exact: "1.0.0"),
        .package(path: "../shared"),
    ],
    targets: [
        .executableTarget(
            name: "avedo-mcp",
            dependencies: [
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "AvedoMCPShared", package: "shared"),
            ],
            path: "Sources/avedo-mcp"
        )
    ]
)
