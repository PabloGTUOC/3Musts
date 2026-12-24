// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ThreeMustsKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v18),
        .watchOS(.v11),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ThreeMustsKit",
            targets: ["ThreeMustsKit"]
        ),
        .library(
            name: "ThreeMustsCore",
            targets: ["ThreeMustsCore"]
        ),
        .library(
            name: "ThreeMustsAPI",
            targets: ["ThreeMustsAPI"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.7.0"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "ThreeMustsAPI",
            dependencies: [
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")
            ],
            exclude: [
                "openapi-generator-config.yaml"
            ]
        ),
        .target(
            name: "ThreeMustsCore",
            dependencies: [
                "ThreeMustsAPI",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession")
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "ThreeMustsKit",
            dependencies: [
                "ThreeMustsCore",
                "ThreeMustsAPI"
            ]
        ),
        .testTarget(
            name: "ThreeMustsKitTests",
            dependencies: [
                "ThreeMustsKit",
                "ThreeMustsCore",
                "ThreeMustsAPI"
            ]
        )
    ]
)
