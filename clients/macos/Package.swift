// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LektorMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "LektorCore", targets: ["LektorCore"]),
        .executable(name: "LektorMac", targets: ["LektorMac"])
    ],
    targets: [
        .target(
            name: "LektorCore",
            path: "Sources/LektorCore"
        ),
        .executableTarget(
            name: "LektorMac",
            dependencies: ["LektorCore"],
            path: "Sources/LektorMac"
        ),
        .executableTarget(
            name: "LektorCoreTests",
            dependencies: ["LektorCore"],
            path: "Tests/LektorCoreTests"
        )
    ]
)
