// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DeckBuilder",
    defaultLocalization: "it",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "DeckCore", targets: ["DeckCore"]),
    ],
    targets: [
        .target(name: "DeckCore"),
        .executableTarget(name: "DeckBuilder", dependencies: ["DeckCore"]),
        .testTarget(name: "DeckCoreTests", dependencies: ["DeckCore"]),
    ]
)
