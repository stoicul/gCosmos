// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "gCosmos",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "gCosmosCore", targets: ["gCosmosCore"]),
        .executable(name: "gCosmos", targets: ["gCosmos"]),
    ],
    targets: [
        .target(
            name: "gCosmosCore",
            path: "Sources/gCosmosCore"
        ),
        .executableTarget(
            name: "gCosmos",
            dependencies: ["gCosmosCore"],
            path: "Sources/gCosmos"
        ),
        .testTarget(
            name: "gCosmosTests",
            dependencies: ["gCosmosCore"],
            path: "Tests/gCosmosTests"
        ),
    ]
)
