import CryptoKit
import Darwin
import Foundation
import PXECore

public struct WindowsMediaQualification: Sendable, Equatable {
    public struct RequiredFile: Codable, Sendable, Equatable {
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

    /// Presence distinguishes inspected-source records from historical records.
    /// Call the resolver before using a catalog record as preparation authority.
    public var isInspectedSource: Bool { metadata.inspectedSource != nil }

    public func classification(
        recipePackID: String? = nil,
        recipePackVersion: String? = nil,
        recipePackManifestSHA256: String? = nil,
        recipeID: String? = nil,
        family: OperatingSystemFamily? = nil,
        supportedFirmware: Set<FirmwareKind>? = nil
    ) -> ISOClassification {
        ISOClassification(
            family: family ?? .windows11,
            displayName: displayName,
            version: "\(metadata.build).\(metadata.servicingBuild)",
            architecture: .x86_64,
            supportedFirmware: supportedFirmware ?? [.bios, .uefiX64],
            requiredRelativePaths: bootAssetPaths,
            recommendation: nil,
            recipeID: recipeID ?? "org.pxestudio.windows11.ltsc2024",
            kernelArguments: [],
            recipePackID: recipePackID,
            recipePackVersion: recipePackVersion,
            recipePackManifestSHA256: recipePackManifestSHA256,
            windowsMedia: metadata
        )
    }

    public func validateMountedLayout(at root: URL) throws {
        if let evidence = metadata.inspectedSource {
            guard evidence.isoSHA256 == isoSHA256, evidence.isoByteCount == isoByteCount else {
                throw ServiceError.importFailed("The inspected Windows source identity is inconsistent.")
            }
            let fresh = try WindowsMediaInspector.inspect(
                mountedAt: root, isoSHA256: isoSHA256, isoByteCount: isoByteCount
            )
            var comparableMetadata = fresh.descriptor.metadata
            // Older records did not bind boot-version facts. Preserve their
            // ordinary source checks without silently granting new capability.
            // Only explicit reinspection persists the newly observed facts.
            if metadata.bootBuild == nil { comparableMetadata.bootBuild = nil }
            if metadata.bootServicingBuild == nil { comparableMetadata.bootServicingBuild = nil }
            comparableMetadata.inspectedSource = try WindowsMediaQualificationResolver.recordInspection(
                metadata: comparableMetadata, isoSHA256: isoSHA256, isoByteCount: isoByteCount,
                requiredFiles: fresh.descriptor.requiredFiles,
                supportedFirmware: fresh.supportedFirmware
            )
            guard comparableMetadata == metadata,
                  fresh.descriptor.requiredFiles == requiredFiles,
                  fresh.supportedFirmware == evidence.supportedFirmware else {
                throw ServiceError.importFailed(
                    "The Windows installation metadata or setup files changed since source inspection. Inspect the ISO again."
                )
            }
            return
        }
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

/// Resolves trusted historical records or a complete, internally consistent
/// inspected-source record. Fresh source/asset integrity is still required by
/// readiness; sessions re-inspect mounted media before binding Windows Setup.
public enum WindowsMediaQualificationResolver {
    public static let inspectedRecipeID = "org.pxestudio.windows.x64"
    public static let inspectionVersion = 1
    public static let inspectionIDPrefix = "inspected-windows-wim-v1-"

    public static func resolve(
        image: ManagedBootImage,
        historicalQualifications: [WindowsMediaQualification] = WindowsMediaQualificationCatalog.builtIn
    ) -> WindowsMediaQualification? {
        guard let metadata = image.classification.windowsMedia else { return nil }
        if let historical = historicalQualifications.first(where: {
            $0.metadata.inspectedSource == nil && $0.isoSHA256 == image.sha256
                && $0.isoByteCount == image.byteCount && $0.metadata == metadata
        }) {
            return historical
        }
        guard let evidence = metadata.inspectedSource,
              evidence.version == inspectionVersion,
              validSHA256(evidence.isoSHA256), validSHA256(evidence.inspectionSHA256),
              evidence.isoByteCount > 0, evidence.isoByteCount == image.byteCount,
              evidence.isoSHA256 == image.sha256,
              image.sourceIntegrityState == .verified,
              image.sourceIntegrity?.sha256 == evidence.isoSHA256,
              image.sourceIntegrity?.byteCount == evidence.isoByteCount,
              metadata.qualificationID == inspectionIDPrefix + evidence.isoSHA256,
              metadata.build >= 10_240, metadata.build <= Int(UInt32.max),
              metadata.servicingBuild >= 0, metadata.servicingBuild <= Int(UInt32.max),
              metadata.bootBuild.map({ (10_240...Int(UInt32.max)).contains($0) }) != false,
              metadata.bootServicingBuild.map({ (0...Int(UInt32.max)).contains($0) }) != false,
              metadata.bootServicingBuild == nil || metadata.bootBuild != nil,
              (1...WindowsWIMInspector.maximumImageCount).contains(metadata.bootIndex),
              validLanguage(metadata.language),
              !metadata.editions.isEmpty, metadata.editions.count <= 64,
              metadata.editions.allSatisfy({ validText($0, maximumBytes: 255) }),
              Set(metadata.editions).count == metadata.editions.count,
              image.classification.family == (metadata.build >= 22_000 ? .windows11 : .windows10),
              image.classification.architecture == .x86_64,
              image.classification.version == "\(metadata.build).\(metadata.servicingBuild)",
              image.classification.recipeID == inspectedRecipeID,
              image.classification.kernelArguments == [],
              image.classification.recommendation == nil,
              validText(image.classification.displayName, maximumBytes: 255),
              evidence.supportedFirmware == [.bios, .uefiX64],
              image.classification.supportedFirmware == evidence.supportedFirmware,
              image.classification.requiredRelativePaths == ["boot/bcd", "boot/boot.sdi", "sources/boot.wim"],
              validRequiredFiles(evidence.requiredFiles, isoByteCount: evidence.isoByteCount),
              let recorded = try? recordInspection(
                  metadata: metadata, isoSHA256: evidence.isoSHA256,
                  isoByteCount: evidence.isoByteCount, requiredFiles: evidence.requiredFiles,
                  supportedFirmware: evidence.supportedFirmware
              ), recorded == evidence else {
            return nil
        }
        return WindowsMediaQualification(
            isoSHA256: evidence.isoSHA256, isoByteCount: evidence.isoByteCount,
            displayName: image.classification.displayName, metadata: metadata,
            requiredFiles: evidence.requiredFiles
        )
    }

    /// Called after the inspector has completed all file and WIM checks. Merely
    /// constructing a classification never creates inspection evidence.
    static func recordInspection(
        metadata: WindowsMediaMetadata,
        isoSHA256: String,
        isoByteCount: Int64,
        requiredFiles: [WindowsMediaQualification.RequiredFile],
        supportedFirmware: Set<FirmwareKind>
    ) throws -> WindowsInspectedSourceEvidence {
        var facts = metadata
        facts.inspectedSource = nil
        let files = requiredFiles.sorted { $0.relativePath < $1.relativePath }
        let material = InspectionMaterial(
            version: inspectionVersion, isoSHA256: isoSHA256, isoByteCount: isoByteCount,
            metadata: facts, requiredFiles: files,
            supportedFirmware: supportedFirmware.map(\.rawValue).sorted()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let digest = SHA256.hash(data: try encoder.encode(material)).map { String(format: "%02x", $0) }.joined()
        return WindowsInspectedSourceEvidence(
            version: inspectionVersion, isoSHA256: isoSHA256, isoByteCount: isoByteCount,
            inspectionSHA256: digest, requiredFiles: files, supportedFirmware: supportedFirmware
        )
    }

    private struct InspectionMaterial: Encodable {
        let version: Int
        let isoSHA256: String
        let isoByteCount: Int64
        let metadata: WindowsMediaMetadata
        let requiredFiles: [WindowsMediaQualification.RequiredFile]
        let supportedFirmware: [String]
    }

    private static func validSHA256(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func validText(_ value: String, maximumBytes: Int) -> Bool {
        !value.isEmpty && value.utf8.count <= maximumBytes
            && value.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }

    private static func validLanguage(_ language: String) -> Bool {
        let parts = language.split(separator: "-", omittingEmptySubsequences: false)
        guard language.utf8.count <= 32, let first = parts.first, (2...8).contains(first.utf8.count),
              first.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }) else { return false }
        return parts.dropFirst().allSatisfy { part in
            (1...8).contains(part.utf8.count) && part.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            }
        }
    }

    private static func validRequiredFiles(
        _ files: [WindowsMediaQualification.RequiredFile], isoByteCount: Int64
    ) -> Bool {
        let wimPaths: Set<String> = ["sources/boot.wim", "sources/install.wim"]
        let hashedPaths: Set<String> = ["boot/bcd", "boot/boot.sdi", "sources/setuphost.exe", "setup.exe", "efi/boot/bootx64.efi"]
        guard files.count == 7, Set(files.map(\.relativePath)) == wimPaths.union(hashedPaths),
              files == files.sorted(by: { $0.relativePath < $1.relativePath }) else { return false }
        for file in files {
            guard file.byteCount > 0, file.byteCount <= isoByteCount else { return false }
            if wimPaths.contains(file.relativePath) {
                guard file.byteCount >= 208, file.sha256 == nil else { return false }
            } else {
                guard let digest = file.sha256, validSHA256(digest) else { return false }
                let limit: Int64
                switch file.relativePath {
                case "boot/bcd": limit = 4 * 1_024 * 1_024
                case "sources/setuphost.exe", "setup.exe": limit = 128 * 1_024 * 1_024
                default: limit = 32 * 1_024 * 1_024
                }
                guard file.byteCount <= limit else { return false }
            }
        }
        return true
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
