// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "screenhalo-mcp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "screenhalo-mcp", path: "Sources/screenhalo-mcp"),
    ]
)
