// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Fumes",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Fumes", path: "Sources/Fumes",
                          swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
