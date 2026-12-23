// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ThreeMustsTools",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", from: "1.7.0")
    ],
    targets: [
        .target(name: "ToolAnchor")
    ]
)
