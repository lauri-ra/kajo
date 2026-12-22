// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KajoKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "KajoKit", targets: ["KajoKit"]),
        .library(name: "KajoIPC", targets: ["KajoIPC"]),
        .executable(name: "kajo-observe", targets: ["KajoObserve"]),
    ],
    targets: [
        .target(name: "KajoKit"),
        .target(name: "KajoIPC", dependencies: ["KajoKit"]),
        .executableTarget(
            name: "KajoObserve",
            dependencies: ["KajoIPC", "KajoKit"],
            // Xcode may link the package as frameworks. Without this path the
            // copy in Kajo.app/Contents/Helpers cannot find them and never starts.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "KajoKitTests", dependencies: ["KajoKit"]),
        .testTarget(name: "KajoIPCTests", dependencies: ["KajoIPC"]),
    ]
)
