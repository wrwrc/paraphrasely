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
        // The command line's argument parsing, apart from the executable so tests can reach it.
        .target(name: "ParaphraseCLI", dependencies: ["ParaphraseKit"]),
        .executableTarget(name: "paraphrase", dependencies: ["ParaphraseKit", "ParaphraseCLI"]),
        .testTarget(
            name: "ParaphraseKitTests",
            dependencies: [
                "ParaphraseKit",
                "ParaphraseCLI",
                .product(name: "PropertyKit", package: "PropertyKit"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
