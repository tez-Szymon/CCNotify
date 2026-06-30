// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "CCNotify",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "CCNotify", targets: ["CCNotify"])
    ],
    targets: [
        .target(name: "CCNotifyCore"),
        .executableTarget(
            name: "CCNotify",
            dependencies: ["CCNotifyCore"]
        ),
        .testTarget(
            name: "CCNotifyCoreTests",
            dependencies: ["CCNotifyCore"]
        )
    ]
)
