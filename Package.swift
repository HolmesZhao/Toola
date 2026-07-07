// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Toola",
    platforms: [
        .iOS(.v16),
        .macOS(.v14)
    ],
    products: [
        .library(name: "ToolaCore", targets: ["ToolaCore"])
    ],
    targets: [
        .target(
            name: "ToolaCore",
            dependencies: [],
            path: "Sources/ToolaCore",
            linkerSettings: [
                .linkedFramework("JavaScriptCore"),
                .linkedFramework("ImageIO")
            ]
        ),
        .testTarget(
            name: "ToolaCoreTests",
            dependencies: ["ToolaCore"],
            path: "Tests/ToolaCoreTests"
        )
    ]
)
