// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "PXEStudio",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "PXECore", targets: ["PXECore"]),
        .library(name: "PXEServiceKit", targets: ["PXEServiceKit"]),
        .executable(name: "IPXease", targets: ["PXEStudioApp"]),
        .executable(name: "PXEStudioDaemon", targets: ["PXEStudioDaemon"]),
        .executable(name: "PXEHTTPServer", targets: ["PXEHTTPServer"]),
        .executable(name: "PXELocalModelRunner", targets: ["PXELocalModelRunner"]),
        .executable(name: "IPXeaseLocalTestSupervisor", targets: ["IPXeaseLocalTestSupervisor"]),
    ],
    dependencies: [
        .package(path: "Packages/PXELlama"),
        .package(
            url: "https://github.com/apple/swift-nio.git",
            exact: "2.101.3"
        ),
        .package(
            url: "https://github.com/sparkle-project/Sparkle.git",
            exact: "2.9.5"
        ),
    ],
    targets: [
        .target(
            name: "PXECore"
        ),
        .target(
            name: "PXEServiceKit",
            dependencies: [
                "PXECore",
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
                .product(name: "NIOFoundationCompat", package: "swift-nio"),
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("Security"),
                .linkedFramework("OpenDirectory"),
                .linkedFramework("NetFS"),
                .linkedFramework("Network"),
                .linkedFramework("vmnet"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreML")
            ]
        ),
        .executableTarget(
            name: "PXEStudioApp",
            dependencies: [
                "PXECore",
                "PXEServiceKit",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .executableTarget(
            name: "PXEStudioDaemon",
            dependencies: ["PXECore", "PXEServiceKit"]
        ),
        .executableTarget(
            name: "PXEHTTPServer",
            dependencies: ["PXECore", "PXEServiceKit"]
        ),
        .executableTarget(
            name: "PXELocalModelRunner",
            dependencies: [
                "PXECore",
                .product(name: "PXELlama", package: "PXELlama"),
            ]
        ),
        .target(
            name: "IPXeaseLocalTestSupervisorCore",
            path: "Sources/IPXeaseLocalTestSupervisor",
            exclude: ["main.c"],
            sources: ["GuardianCore.c"],
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "IPXeaseLocalTestSupervisor",
            dependencies: ["IPXeaseLocalTestSupervisorCore"],
            path: "Sources/IPXeaseLocalTestSupervisor",
            exclude: ["GuardianCore.c", "include"],
            sources: ["main.c"],
            linkerSettings: [.linkedFramework("Security")]
        ),
        .testTarget(
            name: "IPXeaseLocalTestSupervisorTests",
            dependencies: ["IPXeaseLocalTestSupervisorCore"]
        ),
        .testTarget(
            name: "PXECoreTests",
            dependencies: ["PXECore"]
        ),
        .testTarget(
            name: "PXEServiceKitTests",
            dependencies: [
                "PXECore",
                "PXEServiceKit",
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
            ],
            resources: [
                .process("Fixtures")
            ]
        ),
        .testTarget(
            name: "PXEStudioAppTests",
            dependencies: ["PXECore", "PXEServiceKit", "PXEStudioApp"]
        ),
        .testTarget(
            name: "PXEStudioIntegrationTests",
            dependencies: ["PXECore", "PXEServiceKit", "PXEStudioApp"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
