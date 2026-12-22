// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MemoCardCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MemoCardCore",
            targets: ["MemoCardCore"]
        )
    ],
    targets: [
        .target(
            name: "MemoCardCore",
            path: "Sources/MemoCardCore"
        ),
        .testTarget(
            name: "MemoCardCoreTests",
            dependencies: ["MemoCardCore"],
            path: "Tests/MemoCardCoreTests"
        )
    ]
)
