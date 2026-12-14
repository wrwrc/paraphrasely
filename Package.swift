// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Paraphrasely",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ParaphraselyCore", targets: ["ParaphraselyCore"]),
        .library(name: "ParaphraselyUI", targets: ["ParaphraselyUI"]),
        .executable(name: "paraphrasely-previews", targets: ["ParaphraselyPreviews"]),
        .executable(name: "Paraphrasely", targets: ["Paraphrasely"]),
    ],
    dependencies: [
        .package(path: "Packages/ParaphraseKit"),
        .package(path: "Packages/SelectionKit"),
        .package(path: "Packages/PropertyKit"),
    ],
    targets: [
        .target(
            name: "ParaphraselyCore",
            dependencies: [
                .product(name: "ParaphraseKit", package: "ParaphraseKit"),
                .product(name: "SelectionKit", package: "SelectionKit"),
            ]
        ),
        .target(
            name: "ParaphraselyUI",
            dependencies: [
                "ParaphraselyCore",
                .product(name: "ParaphraseKit", package: "ParaphraseKit"),
                .product(name: "SelectionKit", package: "SelectionKit"),
            ]
        ),
        .executableTarget(
            name: "ParaphraselyPreviews",
            dependencies: [
                "ParaphraselyUI",
                "ParaphraselyCore",
                .product(name: "ParaphraseKit", package: "ParaphraseKit"),
                .product(name: "SelectionKit", package: "SelectionKit"),
            ]
        ),
        .executableTarget(
            name: "Paraphrasely",
            dependencies: [
                "ParaphraselyUI",
                "ParaphraselyCore",
                .product(name: "ParaphraseKit", package: "ParaphraseKit"),
                .product(name: "SelectionKit", package: "SelectionKit"),
            ]
        ),
        .testTarget(
            name: "ParaphraselyUITests",
            dependencies: [
                "ParaphraselyUI",
                .product(name: "SelectionKit", package: "SelectionKit"),
            ]
        ),
        .testTarget(
            name: "ParaphraselyCoreTests",
            dependencies: [
                "ParaphraselyCore",
                .product(name: "PropertyKit", package: "PropertyKit"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
