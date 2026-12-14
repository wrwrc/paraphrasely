// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ParaphraseKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ParaphraseKit", targets: ["ParaphraseKit"]),
        .executable(name: "paraphrase", targets: ["paraphrase"]),
    ],
    targets: [
        .target(name: "ParaphraseKit"),
        .executableTarget(name: "paraphrase", dependencies: ["ParaphraseKit"]),
        .testTarget(name: "ParaphraseKitTests", dependencies: ["ParaphraseKit"]),
    ],
    swiftLanguageModes: [.v6]
)
