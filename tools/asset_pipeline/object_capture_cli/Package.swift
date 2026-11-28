// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EcoCaptureCLI",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "EcoCaptureCLI", targets: ["EcoCaptureCLI"])
    ],
    targets: [
        .executableTarget(
            name: "EcoCaptureCLI",
            path: "Sources/EcoCaptureCLI"
        )
    ]
)
