// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ForeloopPilot",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "ForeloopCore", targets: ["ForeloopCore"]),
        .executable(name: "ForeloopPilot", targets: ["ForeloopPilot"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Lakr233/libghostty-spm.git", from: "2.2.2026113001"),
    ],
    targets: [
        .target(name: "ForeloopPTY", path: "Sources/ForeloopPTY"),
        .target(
            name: "ForeloopCore",
            path: "Sources/ForeloopCore"
        ),
        .executableTarget(
            name: "ForeloopPilot",
            dependencies: [
                "ForeloopCore",
                "ForeloopPTY",
                .product(name: "GhosttyTerminal", package: "libghostty-spm"),
                .product(name: "GhosttyKit", package: "libghostty-spm"),
            ],
            path: "Sources/ForeloopPilot",
            resources: [.copy("Resources/Glyphs"), .copy("Resources/Marks"), .copy("Resources/ShellHistory"),
                        .copy("Resources/Fonts"), .copy("Resources/Faces"), .copy("Resources/AgentHighlights.metal")]
        ),
        .testTarget(
            name: "ForeloopCoreTests",
            dependencies: ["ForeloopCore"],
            path: "Tests/ForeloopCoreTests"
        ),
    ],
    swiftLanguageModes: [.v6]
)
