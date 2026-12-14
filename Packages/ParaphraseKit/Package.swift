// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "ParaphraseKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ParaphraseKit", targets: ["ParaphraseKit"]),
        .executable(name: "paraphrase", targets: ["paraphrase"]),
    ],
    dependencies: [
        .package(path: "../PropertyKit")
    ],
    targets: [
        .target(name: "ParaphraseKit"),
        .executableTarget(name: "paraphrase", dependencies: ["ParaphraseKit"]),
        .testTarget(
            name: "ParaphraseKitTests",
            dependencies: [
                "ParaphraseKit",
                .product(name: "PropertyKit", package: "PropertyKit"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
