// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LektorMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "LektorMac", targets: ["LektorMac"])
    ],
    targets: [
        .executableTarget(
            name: "LektorMac",
            path: "Sources/LektorMac"
        )
    ]
)
