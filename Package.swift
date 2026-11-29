// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MacTile",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "TileLayout"),
        .executableTarget(name: "MacTile", dependencies: ["TileLayout"]),
        .testTarget(name: "TileLayoutTests", dependencies: ["TileLayout"]),
        .testTarget(name: "MacTileTests", dependencies: ["MacTile"]),
    ]
)
