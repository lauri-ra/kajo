// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KajoKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "KajoIsland", targets: ["KajoIsland"]),
        .library(name: "KajoAgents", targets: ["KajoAgents"]),
        .library(name: "KajoMusic", targets: ["KajoMusic"]),
        .library(name: "KajoBattery", targets: ["KajoBattery"]),
        .library(name: "KajoControls", targets: ["KajoControls"]),
        .library(name: "KajoHeadphones", targets: ["KajoHeadphones"]),
        .library(name: "KajoFocus", targets: ["KajoFocus"]),
        // Loaded by Apple's `perl`, so it has to be a library file of its own.
        .library(name: "KajoNowPlaying", type: .dynamic, targets: ["KajoNowPlaying"]),
        .library(name: "KajoIPC", targets: ["KajoIPC"]),
        .executable(name: "kajo-observe", targets: ["KajoObserve"]),
    ],
    targets: [
        // The island must never learn about a feature, nor a feature about the
        // island. Keeping both without dependencies makes the compiler check it.
        .target(name: "KajoIsland"),
        .target(name: "KajoAgents"),
        .target(name: "KajoMusic"),
        .target(name: "KajoBattery"),
        .target(name: "KajoControls"),
        .target(name: "KajoHeadphones"),
        .target(name: "KajoFocus"),
        .target(name: "KajoNowPlaying"),
        .target(name: "KajoIPC", dependencies: ["KajoAgents"]),
        .executableTarget(
            name: "KajoObserve",
            dependencies: ["KajoIPC", "KajoAgents"],
            // Xcode may link the package as frameworks. Without this path the
            // copy in Kajo.app/Contents/Helpers cannot find them and never starts.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "KajoIslandTests", dependencies: ["KajoIsland"]),
        .testTarget(name: "KajoAgentsTests", dependencies: ["KajoAgents", "KajoIsland"]),
        .testTarget(name: "KajoMusicTests", dependencies: ["KajoMusic"]),
        .testTarget(name: "KajoBatteryTests", dependencies: ["KajoBattery"]),
        .testTarget(name: "KajoControlsTests", dependencies: ["KajoControls"]),
        .testTarget(name: "KajoHeadphonesTests", dependencies: ["KajoHeadphones"]),
        .testTarget(name: "KajoFocusTests", dependencies: ["KajoFocus"]),
        .testTarget(name: "KajoIPCTests", dependencies: ["KajoIPC", "KajoAgents"]),
    ]
)
