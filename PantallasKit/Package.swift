// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PantallasKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "PantallasKit", targets: ["PantallasKit"]),
    ],
    targets: [
        .target(
            name: "PantallasKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "PantallasKitTests",
            dependencies: ["PantallasKit"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
