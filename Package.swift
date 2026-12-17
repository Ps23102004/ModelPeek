// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ModelPeek",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ModelHeaderKit", targets: ["ModelHeaderKit"]),
        .executable(name: "modelpeek", targets: ["modelpeek"]),
    ],
    targets: [
        .target(name: "ModelHeaderKit"),
        .executableTarget(name: "modelpeek", dependencies: ["ModelHeaderKit"]),
        .testTarget(name: "ModelHeaderKitTests", dependencies: ["ModelHeaderKit"]),
    ]
)
