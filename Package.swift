// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ClaudeCodeButler",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "ButlerCore", targets: ["ButlerCore"]),
        .library(name: "ButlerDesignSystem", targets: ["ButlerDesignSystem"]),
        .executable(name: "ClaudeCodeButler", targets: ["ClaudeCodeButlerApp"])
    ],
    targets: [
        .target(
            name: "ButlerCore",
            resources: [
                .copy("Resources/default-models.json")
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .target(name: "AquaForge"),
        .target(
            name: "ButlerDesignSystem",
            dependencies: ["ButlerCore", "AquaForge"]
        ),
        .executableTarget(
            name: "ClaudeCodeButlerApp",
            dependencies: ["ButlerCore", "ButlerDesignSystem"]
        ),
        .testTarget(
            name: "ClaudeCodeButlerAppTests",
            dependencies: ["ClaudeCodeButlerApp", "ButlerDesignSystem", "ButlerCore"]
        ),
        .testTarget(
            name: "ButlerDesignSystemTests",
            dependencies: ["ButlerDesignSystem"]
        ),
        .testTarget(
            name: "ButlerCoreTests",
            dependencies: ["ButlerCore"]
        )
    ]
)
