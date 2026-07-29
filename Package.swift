// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LitoralPriceTracker",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LitoralPriceTracker", targets: ["LitoralPriceTracker"]),
        .executable(name: "litoral-build", targets: ["litoral-build"]),
        .library(name: "LitoralCore", targets: ["LitoralCore"])
    ],
    targets: [
        .target(
            name: "LitoralCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "LitoralPriceTracker",
            dependencies: ["LitoralCore"],
            resources: [
                .copy("Resources/litoral.sqlite")
            ]
        ),
        .executableTarget(
            name: "litoral-build",
            dependencies: ["LitoralCore"]
        ),
        .testTarget(
            name: "LitoralCoreTests",
            dependencies: ["LitoralCore"]
        )
    ]
)
