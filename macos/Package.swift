// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "gCosmos",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "gCosmos", targets: ["gCosmos"])
    ],
    targets: [
        .executableTarget(
            name: "gCosmos",
            path: "Sources/gCosmos"
        )
    ]
)
