// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Porthole",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .target(name: "PortholeCore"),
        .executableTarget(
            name: "Porthole",
            dependencies: ["PortholeCore"]
        ),
        .testTarget(
            name: "PortholeCoreTests",
            dependencies: ["PortholeCore"]
        ),
    ]
)
