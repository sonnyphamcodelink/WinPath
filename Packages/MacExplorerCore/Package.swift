// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "MacExplorerCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MacExplorerCore",
            targets: ["MacExplorerCore"]
        )
    ],
    targets: [
        .target(
            name: "MacExplorerCore"
        ),
        .testTarget(
            name: "MacExplorerCoreTests",
            dependencies: ["MacExplorerCore"]
        )
    ]
)
