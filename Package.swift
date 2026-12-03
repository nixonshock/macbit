// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacBit",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MacBit",
            path: "Sources/MacBit"
        )
    ]
)
