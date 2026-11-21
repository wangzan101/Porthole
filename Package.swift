// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "AndroidMirror",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .target(name: "AndroidMirrorCore"),
        .executableTarget(
            name: "AndroidMirrorApp",
            dependencies: ["AndroidMirrorCore"]
        ),
        .testTarget(
            name: "AndroidMirrorCoreTests",
            dependencies: ["AndroidMirrorCore"]
        ),
    ]
)
