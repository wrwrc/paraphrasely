// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "SelectionKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SelectionKit", targets: ["SelectionKit"]),
        .executable(name: "selection-probe", targets: ["selection-probe"]),
    ],
    dependencies: [
        .package(path: "../PropertyKit")
    ],
    targets: [
        .target(
            name: "SelectionKit",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(
            name: "selection-probe",
            dependencies: ["SelectionKit"]
        ),
        .testTarget(
            name: "SelectionKitTests",
            dependencies: [
                "SelectionKit",
                .product(name: "PropertyKit", package: "PropertyKit"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
