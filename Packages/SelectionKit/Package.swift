// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SelectionKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SelectionKit", targets: ["SelectionKit"]),
        .executable(name: "selection-probe", targets: ["selection-probe"]),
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
            dependencies: ["SelectionKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
