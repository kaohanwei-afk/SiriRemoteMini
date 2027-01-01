// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SiriRemoteMini",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "RemoteCore", targets: ["RemoteCore"]),
        .executable(name: "SiriRemoteMini", targets: ["SiriRemoteMini"])
    ],
    targets: [
        .target(
            name: "CMultitouchShim",
            path: "Sources/CMultitouchShim",
            publicHeadersPath: "include"
        ),
        .target(
            name: "RemoteCore",
            path: "Sources/RemoteCore"
        ),
        .executableTarget(
            name: "SiriRemoteMini",
            dependencies: ["RemoteCore", "CMultitouchShim"],
            path: "Sources/SiriRemoteMini",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Cocoa"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .testTarget(
            name: "RemoteCoreTests",
            dependencies: ["RemoteCore"],
            path: "Tests/RemoteCoreTests"
        )
    ]
)
