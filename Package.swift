// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "MacBrush",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "MacBrush",
            targets: ["MacBrush"]
        )
    ],
    targets: [
        .executableTarget(
            name: "MacBrush",
            path: "Sources/MacBrush"
        )
    ]
)
