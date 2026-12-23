// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ThreeMustsKit",
    platforms: [
        .iOS(.v18),
        .watchOS(.v11)
    ],
    products: [
        .library(
            name: "ThreeMustsKit",
            targets: ["ThreeMustsKit"]
        )
    ],
    targets: [
        .target(
            name: "ThreeMustsKit"
        ),
        .testTarget(
            name: "ThreeMustsKitTests",
            dependencies: ["ThreeMustsKit"]
        )
    ]
)
