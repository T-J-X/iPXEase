import Darwin
import Foundation
import PXECore

public struct WindowsMediaQualification: Sendable, Equatable {
    public struct RequiredFile: Sendable, Equatable {
        public var relativePath: String
        public var byteCount: Int64
        public var sha256: String?

        public init(relativePath: String, byteCount: Int64, sha256: String? = nil) {
            self.relativePath = relativePath
            self.byteCount = byteCount
            self.sha256 = sha256
        }
    }

    public var isoSHA256: String
    public var isoByteCount: Int64
    public var displayName: String
    public var metadata: WindowsMediaMetadata
    public var requiredFiles: [RequiredFile]

    public init(
        isoSHA256: String,
        isoByteCount: Int64,
        displayName: String,
        metadata: WindowsMediaMetadata,
        requiredFiles: [RequiredFile]
    ) {
        self.isoSHA256 = isoSHA256
        self.isoByteCount = isoByteCount
        self.displayName = displayName
        self.metadata = metadata
        self.requiredFiles = requiredFiles
    }

    public var bootAssetPaths: [String] {
        ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"]
    }

    public func classification(
        recipePackID: String? = nil,
        recipePackVersion: String? = nil,
        recipePackManifestSHA256: String? = nil
    ) -> ISOClassification {
        ISOClassification(
            family: .windows11,
            displayName: displayName,
            version: "\(metadata.build).\(metadata.servicingBuild)",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: bootAssetPaths,
            recommendation: nil,
            recipeID: "org.pxestudio.windows11.ltsc2024",
            kernelArguments: [],
            recipePackID: recipePackID,
            recipePackVersion: recipePackVersion,
            recipePackManifestSHA256: recipePackManifestSHA256,
            windowsMedia: metadata
        )
    }

    public func validateMountedLayout(at root: URL) throws {
        for required in requiredFiles {
            let candidate = try safeRegularFile(required.relativePath, beneath: root)
            var metadata = stat()
            guard lstat(candidate.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  Int64(metadata.st_size) == required.byteCount else {
                throw ServiceError.importFailed(
                    "The exact Windows qualification matched the ISO digest, but \(required.relativePath) did not match its qualified byte count."
                )
            }
            if let expectedSHA256 = required.sha256 {
                guard expectedSHA256.count == 64,
                      expectedSHA256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
                      try bootPublicationSHA256(of: candidate) == expectedSHA256 else {
                    throw ServiceError.importFailed(
                        "The exact Windows qualification matched the ISO digest, but \(required.relativePath) did not match its qualified content identity."
                    )
                }
            }
        }
    }

    private func safeRegularFile(_ relativePath: String, beneath root: URL) throws -> URL {
        let managed = try PXECore.ManagedRelativePath(relativePath)
        let canonicalRoot = root.standardizedFileURL
        var rootMetadata = stat()
        guard lstat(canonicalRoot.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR else {
            throw ServiceError.unsafePath("The mounted Windows media root is not a regular directory.")
        }
        var current = canonicalRoot
        for (index, component) in managed.components.enumerated() {
            current.appendPathComponent(component)
            var metadata = stat()
            guard lstat(current.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT != S_IFLNK else {
                throw ServiceError.unsafePath("A qualified Windows media path is missing or symbolic.")
            }
            if index < managed.components.count - 1 {
                guard metadata.st_mode & S_IFMT == S_IFDIR else {
                    throw ServiceError.unsafePath("A qualified Windows media path component is not a directory.")
                }
            } else {
                guard metadata.st_mode & S_IFMT == S_IFREG, metadata.st_size > 0 else {
                    throw ServiceError.unsafePath("A qualified Windows media asset is not a regular non-empty file.")
                }
            }
        }
        return current
    }
}

public enum WindowsMediaQualificationCatalog {
    /// Exact metadata was inspected from both WIM XML records in the retained
    /// source identified by this complete ISO digest. An arbitrary Windows ISO
    /// with the same layout never reaches this record.
    public static let builtIn: [WindowsMediaQualification] = [
        WindowsMediaQualification(
            isoSHA256: "4f59662a96fc1da48c1b415d6c369d08af55ddd64e8f1c84e0166d9e50405d7a",
            isoByteCount: 5_144_817_664,
            displayName: "Windows 11 IoT Enterprise LTSC 2024",
            metadata: WindowsMediaMetadata(
                qualificationID: "windows11-ltsc2024-en-us-amd64-26100.1742-f6b14814",
                build: 26_100,
                servicingBuild: 1_742,
                language: "en-US",
                bootIndex: 2,
                editions: [
                    "Windows 11 Enterprise LTSC 2024",
                    "Windows 11 IoT Enterprise LTSC 2024",
                    "Windows 11 IoT Enterprise Subscription LTSC 2024",
                ]
            ),
            requiredFiles: [
                .init(relativePath: "boot/bcd", byteCount: 16_384),
                .init(relativePath: "boot/boot.sdi", byteCount: 3_170_304),
                .init(relativePath: "sources/boot.wim", byteCount: 539_092_340),
                .init(relativePath: "sources/install.wim", byteCount: 4_332_322_774),
                .init(
                    relativePath: "sources/setuphost.exe",
                    byteCount: 910_776,
                    sha256: "38ff494411bcf5d43d8d60924a5592e3a703aae9b2785930c058cb1c291e6f11"
                ),
                .init(relativePath: "setup.exe", byteCount: 99_896),
            ]
        ),
    ]

    public static func match(sha256: String, byteCount: Int64) -> WindowsMediaQualification? {
        builtIn.first { $0.isoSHA256 == sha256 && $0.isoByteCount == byteCount }
    }
}
