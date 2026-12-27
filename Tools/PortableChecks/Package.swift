// swift-tools-version: 6.4
// Staged in a temporary directory by Scripts/check-portable.py.
// Dependencies here are for tests only. The app keeps its own package graph.
import PackageDescription

let package = Package(
    name: "PortableChecks",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "PXECore"),
        .executableTarget(name: "RuntimeManifestVerifier"),
        .executableTarget(name: "UpdateArchiveVerifier"),
        .target(name: "PXEServiceKit", dependencies: ["PXECore"], path: "PortableSources/PXEServiceKit"),
        .testTarget(name: "PXEServiceKitTests", dependencies: ["PXECore", "PXEServiceKit"]),
        .target(name: "PXEStudioApp", dependencies: ["PXECore"], path: "PortableSources/PXEStudioApp"),
        .testTarget(name: "PXEStudioAppTests", dependencies: ["PXECore", "PXEStudioApp"]),
        .testTarget(name: "PXECoreTests", dependencies: ["PXECore"]),
        .testTarget(name: "PXEStudioIntegrationTests"),
    ],
    swiftLanguageModes: [.v6]
)

#if os(Linux)
// Use Apple's API-compatible implementation only in this Linux test package.
package.dependencies.append(.package(url: "https://github.com/apple/swift-crypto.git", exact: "3.15.1"))
package.targets.append(.target(name: "CryptoKit", dependencies: [.product(name: "Crypto", package: "swift-crypto")]))
package.targets.append(.target(name: "PortablePOSIX"))
package.targets.append(.systemLibrary(name: "SQLite3", pkgConfig: "sqlite3"))
package.targets.append(.systemLibrary(name: "zlib", pkgConfig: "zlib"))
for target in package.targets {
    if ["PXECore", "PXECoreTests", "PXEServiceKit", "RuntimeManifestVerifier", "UpdateArchiveVerifier"].contains(target.name) {
        target.dependencies.append("CryptoKit")
    }
    if ["PXEServiceKit", "PXEServiceKitTests"].contains(target.name) {
        target.dependencies.append("SQLite3")
    }
    if ["PXECore", "PXECoreTests"].contains(target.name) {
        target.dependencies.append("zlib")
    }
    // Keep the Darwin alias local to the modules that import it. The generated
    // test runner and other targets can still import Glibc independently.
    if ["PXECore", "PXECoreTests", "PXEServiceKit", "PXEServiceKitTests"].contains(target.name) {
        target.dependencies.append("PortablePOSIX")
        target.swiftSettings = [.unsafeFlags(["-module-alias", "Darwin=PortablePOSIX"])]
    }
}
#endif
