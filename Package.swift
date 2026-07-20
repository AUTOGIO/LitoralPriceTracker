// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LitoralPriceTracker",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "LitoralPriceTracker",
            resources: [
                .copy("Resources/litoral.sqlite")
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
