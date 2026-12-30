// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Nucleus",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Nucleus", targets: ["Nucleus"]),
        .executable(name: "nucleus-cli", targets: ["NucleusCLI"]),
        .executable(name: "NucleusFinder", targets: ["NucleusFinder"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        .target(name: "NucleusCore", path: "Nucleus/Core"),
        .executableTarget(
            name: "Nucleus",
            dependencies: ["NucleusCore", .product(name: "Sparkle", package: "Sparkle")],
            path: "Nucleus",
            exclude: ["Core", "Resources"],
            sources: ["App", "UI"]
        ),
        .executableTarget(name: "NucleusCLI", dependencies: ["NucleusCore"], path: "NucleusCLI"),
        .executableTarget(
            name: "NucleusFinder",
            dependencies: ["NucleusCore"],
            path: "NucleusFinder",
            exclude: ["Resources"],
            linkerSettings: [.linkedFramework("FinderSync")]
        ),
        .target(name: "TestSupport", dependencies: ["NucleusCore"], path: "Tests/TestSupport"),
        .testTarget(name: "NucleusCoreTests", dependencies: ["NucleusCore", "TestSupport"], path: "Tests/NucleusCoreTests"),
        .testTarget(name: "NucleusTests", dependencies: ["Nucleus", "NucleusCore", "TestSupport"], path: "Tests/NucleusTests"),
    ]
)
