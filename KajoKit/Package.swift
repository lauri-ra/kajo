// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KajoKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "KajoKit", targets: ["KajoKit"])
    ],
    targets: [
        .target(name: "KajoKit"),
        .testTarget(name: "KajoKitTests", dependencies: ["KajoKit"]),
    ]
)
