// swift-tools-version: 6.4

import PackageDescription

// Explicitly prepared by Scripts/fetch-local-model.sh from the official pinned
// archive in Resources/App/ThirdParty/local-model/model-manifest.json. Upstream
// nests its XCFramework under build-apple/, so it is not a remote binary-target
// archive with the XCFramework at its root. Never substitute unverified bytes.
let package = Package(
    name: "PXELlama",
    platforms: [.macOS(.v26)],
    products: [.library(name: "PXELlama", targets: ["llama"])],
    targets: [
        .binaryTarget(name: "llama", path: "Artifacts/llama.xcframework"),
    ]
)
