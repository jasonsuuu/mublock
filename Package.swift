// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacBlockUpdates",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "mublock", targets: ["mublock"]),
        .executable(name: "MublockApp", targets: ["MublockApp"]),
        .library(name: "MacBlockUpdatesCore", targets: ["MacBlockUpdatesCore"])
    ],
    targets: [
        .target(
            name: "MacBlockUpdatesCore",
            path: "Sources/MacBlockUpdatesCore"
        ),
        .executableTarget(
            name: "mublock",
            dependencies: ["MacBlockUpdatesCore"],
            path: "Sources/mublock"
        ),
        .executableTarget(
            name: "MublockApp",
            dependencies: ["MacBlockUpdatesCore"],
            path: "Sources/MublockApp"
        ),
        .testTarget(
            name: "MacBlockUpdatesCoreTests",
            dependencies: ["MacBlockUpdatesCore"],
            path: "Tests/MacBlockUpdatesCoreTests"
        )
    ]
)
