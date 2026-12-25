// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CleanBrew",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CleanBrew", targets: ["CleanBrew"]),
        .executable(name: "cleanbrew-cli", targets: ["CleanBrewCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        .target(name: "CleanBrewCore", path: "CleanBrew/Core"),
        .executableTarget(
            name: "CleanBrew",
            dependencies: ["CleanBrewCore", .product(name: "Sparkle", package: "Sparkle")],
            path: "CleanBrew",
            exclude: ["Core", "Resources"],
            sources: ["App", "UI"]
        ),
        .executableTarget(name: "CleanBrewCLI", dependencies: ["CleanBrewCore"], path: "CleanBrewCLI"),
        .testTarget(name: "CleanBrewCoreTests", dependencies: ["CleanBrewCore"], path: "Tests/CleanBrewCoreTests"),
    ]
)
