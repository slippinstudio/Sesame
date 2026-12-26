// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SesameCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SesameCore", targets: ["SesameCore"])
    ],
    targets: [
        .target(
            name: "SesameCore",
            path: "App/Core"
        ),
        .testTarget(
            name: "SesameCoreTests",
            dependencies: ["SesameCore"],
            path: "Tests/SesameCoreTests"
        )
    ]
)
