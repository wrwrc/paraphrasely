// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PropertyKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PropertyKit", targets: ["PropertyKit"])
    ],
    targets: [
        .target(name: "PropertyKit"),
        .testTarget(name: "PropertyKitTests", dependencies: ["PropertyKit"]),
    ],
    swiftLanguageModes: [.v6]
)
