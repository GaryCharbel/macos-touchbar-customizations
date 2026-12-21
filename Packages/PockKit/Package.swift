// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "PockKit",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "PockKit", targets: ["PockKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/roberthein/TinyConstraints.git", .exact("4.0.2"))
    ],
    targets: [
        .target(
            name: "PockKit",
            dependencies: ["TinyConstraints"],
            path: "PockKit"
        ),
        .testTarget(
            name: "PockKitTests",
            dependencies: ["PockKit"],
            path: "Tests/PockKitTests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
