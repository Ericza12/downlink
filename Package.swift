// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Downlink",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Downlink", targets: ["Downlink"]),
        .executable(name: "downlink-cli", targets: ["DownlinkCLI"]),
        .library(name: "DownlinkCore", targets: ["DownlinkCore"])
    ],
    targets: [
        .target(name: "DownlinkCore"),
        .executableTarget(
            name: "Downlink",
            dependencies: ["DownlinkCore"]
        ),
        .executableTarget(
            name: "DownlinkCLI",
            dependencies: ["DownlinkCore"]
        )
    ]
)
