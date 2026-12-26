import CryptoKit
import Darwin
import Foundation
import PXECore

/// Deterministic facts from a mounted Windows installation source. Inspection
/// does not attest its publisher, the contents of a WIM's file streams, or a
/// successful boot/install. Readiness and session publication remain separate.
public struct WindowsMediaInspection: Sendable, Equatable {
    public let descriptor: WindowsMediaQualification
    public let supportedFirmware: Set<FirmwareKind>
    public let bootWIM: WindowsWIMInspection
    public let installWIM: WindowsWIMInspection
}

public enum WindowsMediaInspectionError: Error, LocalizedError, Sendable, Equatable {
    case invalidSourceIdentity
    case unreadableMedia
    case unsafePath(String)
    case missingRequiredFile(String)
    case unsupportedInstallationLayout
    case unsupportedArchitecture
    case unsupportedWindowsVersion
    case invalidBootImage
    case incompleteInstallMetadata
    case conflictingInstallMetadata
    case invalidPortableExecutable(String)
    case inspectionLimitExceeded(String)
    case mediaChanged

    public var errorDescription: String? {
        switch self {
        case .invalidSourceIdentity:
            "Verify the complete source ISO before inspecting its Windows installation files."
        case .unreadableMedia:
            "The mounted Windows installation media could not be read. Locate the source again."
        case .unsafePath(let path):
            "The Windows media path \(path) contains a link or an unsupported file type. Use an intact installation ISO."
        case .missingRequiredFile(let path):
            "The Windows installation media is missing \(path). Use a complete Windows installation ISO."
        case .unsupportedInstallationLayout:
            "This Windows preparation route needs sources/install.wim. ESD and split SWM installation images need conversion to a single WIM before they can be prepared."
        case .unsupportedArchitecture:
            "This Windows boot route supports x64 WinPE and x64 installation images. Choose an x64 Windows ISO."
        case .unsupportedWindowsVersion:
            "This Windows boot route supports Windows 10 and Windows 11 client installation media. Choose a supported installation ISO."
        case .invalidBootImage:
            "The Windows boot WIM does not select a complete Windows PE boot image. Use Windows installation media with a valid boot image."
        case .incompleteInstallMetadata:
            "The installation WIM is missing its Windows edition, build, or language metadata. Use an intact installation ISO."
        case .conflictingInstallMetadata:
            "The installation WIM combines editions with different builds or default languages. Prepare separate, consistent installation media."
        case .invalidPortableExecutable(let path):
            "The Windows setup or boot executable \(path) has an invalid or incompatible PE structure. Use an intact x64 installation ISO."
        case .inspectionLimitExceeded(let path):
            "The Windows media file \(path) exceeds the supported inspection bounds."
        case .mediaChanged:
            "The Windows installation media changed during inspection. Locate and inspect it again."
        }
    }
}

/// Inspects standard, single-WIM x64 client installation media without a
/// filename/hash allowlist or an external servicing dependency. The caller owns
/// the read-only mount and the verified original ISO identity. This never writes
/// to source material or publishes a boot profile.
public enum WindowsMediaInspector {
    private static let maximumSetupBytes: Int64 = 128 * 1_024 * 1_024
    private static let maximumSmallBootBytes: Int64 = 32 * 1_024 * 1_024
    private static let maximumPEHeaderOffset = 1_024 * 1_024

    public static func inspect(
        mountedAt root: URL,
        isoSHA256: String,
        isoByteCount: Int64,
        interruptionCheck: @Sendable () throws -> Void = {}
    ) throws -> WindowsMediaInspection {
        guard isoByteCount > 0, isoSHA256.utf8.count == 64,
              isoSHA256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw WindowsMediaInspectionError.invalidSourceIdentity
        }
        try interruptionCheck()
        let directory = try MediaDirectory(root: root)
        defer { directory.close() }
        var snapshots: [(String, stat)] = []
        var requiredFiles: [WindowsMediaQualification.RequiredFile] = []

        func inspectWIM(_ path: String) throws -> WindowsWIMInspection {
            try directory.withFile(path, maximumBytes: isoByteCount) { descriptor, metadata in
                try interruptionCheck()
                let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
                let result = try WindowsWIMInspector.inspect(fileHandle: handle)
                try interruptionCheck()
                snapshots.append((path, metadata))
                // Complete ISO identity and the existing extracted-asset
                // integrity workflow bind the large WIM streams. Avoid a
                // redundant multi-gigabyte hash during metadata inspection.
                requiredFiles.append(.init(relativePath: path, byteCount: Int64(metadata.st_size)))
                return result
            }
        }

        let installWIM: WindowsWIMInspection
        do {
            installWIM = try inspectWIM("sources/install.wim")
        } catch WindowsMediaInspectionError.missingRequiredFile("sources/install.wim") {
            if try directory.fileExists("sources/install.esd") || directory.fileExists("sources/install.swm") {
                throw WindowsMediaInspectionError.unsupportedInstallationLayout
            }
            throw WindowsMediaInspectionError.missingRequiredFile("sources/install.wim")
        }
        let bootWIM = try inspectWIM("sources/boot.wim")
        let metadata = try mediaMetadata(bootWIM: bootWIM, installWIM: installWIM, isoSHA256: isoSHA256)

        let smallFiles: [(String, Int64, PEKind?)] = [
            ("boot/bcd", 4 * 1_024 * 1_024, nil),
            ("boot/boot.sdi", maximumSmallBootBytes, nil),
            ("sources/setuphost.exe", maximumSetupBytes, .setupHost),
            ("setup.exe", maximumSetupBytes, .setupLauncher),
            ("efi/boot/bootx64.efi", maximumSmallBootBytes, .efiLoader),
        ]
        for (path, limit, kind) in smallFiles {
            try interruptionCheck()
            try directory.withFile(path, maximumBytes: min(limit, isoByteCount)) { descriptor, information in
                if let kind {
                    try validatePE(descriptor, byteCount: Int64(information.st_size), path: path,
                                   kind: kind, interruptionCheck: interruptionCheck)
                }
                let digest = try sha256(descriptor, byteCount: Int64(information.st_size),
                                        interruptionCheck: interruptionCheck)
                snapshots.append((path, information))
                requiredFiles.append(.init(relativePath: path, byteCount: Int64(information.st_size), sha256: digest))
            }
        }

        // Reopen through the same root descriptor: a pathname replacement must
        // not silently bind records to a different source after their read.
        for (path, snapshot) in snapshots {
            try interruptionCheck()
            try directory.withFile(path, maximumBytes: isoByteCount) { _, current in
                guard unchanged(snapshot, current) else { throw WindowsMediaInspectionError.mediaChanged }
            }
        }
        try directory.verifyRoot()
        try interruptionCheck()
        let suffix = metadata.editions.count == 1 ? "" : " (\(metadata.editions.count) editions)"
        var firstEdition = metadata.editions[0]
        while firstEdition.utf8.count + suffix.utf8.count > 255 { firstEdition.removeLast() }
        if firstEdition.isEmpty { firstEdition = metadata.build >= 22_000 ? "Windows 11" : "Windows 10" }
        let displayName = firstEdition + suffix
        let files = requiredFiles.sorted { $0.relativePath < $1.relativePath }
        var boundMetadata = metadata
        boundMetadata.inspectedSource = try WindowsMediaQualificationResolver.recordInspection(
            metadata: metadata, isoSHA256: isoSHA256, isoByteCount: isoByteCount,
            requiredFiles: files, supportedFirmware: [.bios, .uefiX64]
        )
        let descriptor = WindowsMediaQualification(
            isoSHA256: isoSHA256, isoByteCount: isoByteCount, displayName: displayName,
            metadata: boundMetadata, requiredFiles: files
        )
        return WindowsMediaInspection(descriptor: descriptor, supportedFirmware: [.bios, .uefiX64],
                                      bootWIM: bootWIM, installWIM: installWIM)
    }

    private static func mediaMetadata(
        bootWIM: WindowsWIMInspection, installWIM: WindowsWIMInspection, isoSHA256: String
    ) throws -> WindowsMediaMetadata {
        guard let boot = bootWIM.bootImage, boot.isWindowsPE,
              boot.versionMajor == 10, boot.versionMinor == 0,
              let bootBuild = boot.build, bootBuild >= 10_240 else {
            throw WindowsMediaInspectionError.invalidBootImage
        }
        guard boot.architecture == .x86_64,
              installWIM.entries.allSatisfy({ $0.architecture == .x86_64 }) else {
            throw WindowsMediaInspectionError.unsupportedArchitecture
        }
        guard !installWIM.entries.isEmpty, installWIM.entries.count <= 64 else {
            throw WindowsMediaInspectionError.incompleteInstallMetadata
        }
        guard installWIM.entries.allSatisfy({
            $0.versionMajor == 10 && $0.versionMinor == 0 && $0.installationType == "Client"
        }) else {
            throw WindowsMediaInspectionError.unsupportedWindowsVersion
        }
        guard let first = installWIM.entries.first,
              let build = first.build, build >= 10_240,
              let servicingBuild = first.servicingBuild,
              let language = first.language, validLanguage(language),
              installWIM.entries.allSatisfy({
                  validText($0.name, maximumBytes: 255) && validText($0.editionID, maximumBytes: 255)
                      && $0.build != nil && $0.servicingBuild != nil
                      && ($0.defaultLanguage != nil || $0.languages.count == 1)
                      && $0.language.map(validLanguage) == true
              }) else {
            throw WindowsMediaInspectionError.incompleteInstallMetadata
        }
        guard installWIM.entries.allSatisfy({
            $0.build == build && $0.servicingBuild == servicingBuild && $0.language == language
        }) else {
            throw WindowsMediaInspectionError.conflictingInstallMetadata
        }
        let editions = installWIM.entries.compactMap(\.name)
        guard Set(editions).count == editions.count else {
            throw WindowsMediaInspectionError.conflictingInstallMetadata
        }
        return WindowsMediaMetadata(
            qualificationID: "inspected-windows-wim-v1-\(isoSHA256)",
            build: Int(build), servicingBuild: Int(servicingBuild), language: language,
            bootIndex: bootWIM.bootIndex, editions: editions,
            bootBuild: Int(bootBuild), bootServicingBuild: boot.servicingBuild.map { Int($0) }
        )
    }

    private static func validText(_ value: String?, maximumBytes: Int) -> Bool {
        guard let value, !value.isEmpty, value.utf8.count <= maximumBytes else { return false }
        return value.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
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

    private enum PEKind { case setupHost, setupLauncher, efiLoader }

    /// Bounded structural checks against Microsoft's PE/COFF specification.
    /// These checks do not validate Authenticode or qualify Secure Boot.
    private static func validatePE(
        _ descriptor: Int32, byteCount: Int64, path: String, kind: PEKind,
        interruptionCheck: @Sendable () throws -> Void
    ) throws {
        func invalid() -> WindowsMediaInspectionError { .invalidPortableExecutable(path) }
        guard byteCount >= 64 else { throw invalid() }
        let dos = try read(descriptor, offset: 0, count: 64, interruptionCheck: interruptionCheck)
        guard dos[0] == 0x4D, dos[1] == 0x5A else { throw invalid() }
        let peOffset = integer(dos, at: 0x3C, count: 4)
        guard peOffset >= 64, peOffset <= maximumPEHeaderOffset,
              peOffset <= UInt64(byteCount) - 24 else { throw invalid() }
        let coff = try read(descriptor, offset: peOffset, count: 24, interruptionCheck: interruptionCheck)
        guard Array(coff.prefix(4)) == [0x50, 0x45, 0, 0] else { throw invalid() }
        let machine = integer(coff, at: 4, count: 2)
        let sectionCount = integer(coff, at: 6, count: 2)
        let optionalSize = integer(coff, at: 20, count: 2)
        let characteristics = integer(coff, at: 22, count: 2)
        let allowsI386 = kind == .setupLauncher
        guard machine == 0x8664 || (allowsI386 && machine == 0x14C),
              sectionCount > 0, sectionCount <= 96,
              characteristics & 0x02 != 0,
              // Windows bootx64.efi can carry IMAGE_FILE_DLL. Its EFI
              // subsystem, architecture and executable entry point identify
              // the loader; ordinary Setup programs must still be EXEs.
              (kind == .efiLoader || characteristics & 0x2000 == 0),
              optionalSize >= 96, optionalSize <= 4_096 else { throw invalid() }
        let tableBytes = optionalSize + sectionCount * 40
        let optionalOffset = peOffset + 24
        guard optionalOffset <= UInt64(byteCount), tableBytes <= UInt64(byteCount) - optionalOffset else {
            throw invalid()
        }
        let headers = try read(descriptor, offset: optionalOffset, count: Int(tableBytes),
                               interruptionCheck: interruptionCheck)
        let isPE32Plus = machine == 0x8664
        let baseSize = isPE32Plus ? 112 : 96
        guard integer(headers, at: 0, count: 2) == (isPE32Plus ? 0x20B : 0x10B),
              optionalSize >= baseSize else { throw invalid() }
        let directoryCount = integer(headers, at: isPE32Plus ? 108 : 92, count: 4)
        guard directoryCount <= (optionalSize - UInt64(baseSize)) / 8 else { throw invalid() }
        let sectionAlignment = integer(headers, at: 32, count: 4)
        let fileAlignment = integer(headers, at: 36, count: 4)
        let imageSize = integer(headers, at: 56, count: 4)
        let headerSize = integer(headers, at: 60, count: 4)
        let entryPoint = integer(headers, at: 16, count: 4)
        let subsystem = integer(headers, at: 68, count: 2)
        guard fileAlignment > 0, fileAlignment <= 65_536, isPowerOfTwo(fileAlignment),
              sectionAlignment >= fileAlignment, isPowerOfTwo(sectionAlignment),
              (sectionAlignment < 4_096 ? sectionAlignment == fileAlignment : fileAlignment >= 512),
              imageSize > 0, imageSize % sectionAlignment == 0,
              headerSize >= optionalOffset + tableBytes, headerSize <= UInt64(byteCount),
              headerSize % fileAlignment == 0, entryPoint > 0, entryPoint < imageSize,
              (kind == .efiLoader ? (subsystem == 10 || subsystem == 16) : (subsystem == 2 || subsystem == 3)) else {
            throw invalid()
        }
        var executableEntryPoint = false
        var rawRanges: [Range<UInt64>] = []
        var virtualRanges: [Range<UInt64>] = []
        for index in 0..<Int(sectionCount) {
            let start = Int(optionalSize) + index * 40
            let virtualSize = integer(headers, at: start + 8, count: 4)
            let virtualAddress = integer(headers, at: start + 12, count: 4)
            let rawSize = integer(headers, at: start + 16, count: 4)
            let rawOffset = integer(headers, at: start + 20, count: 4)
            let flags = integer(headers, at: start + 36, count: 4)
            let mappedSize = max(virtualSize, rawSize)
            guard virtualAddress % sectionAlignment == 0, virtualAddress >= headerSize,
                  mappedSize > 0, virtualAddress <= imageSize, mappedSize <= imageSize - virtualAddress else {
                throw invalid()
            }
            let virtualRange = virtualAddress..<(virtualAddress + mappedSize)
            guard virtualRanges.allSatisfy({ !$0.overlaps(virtualRange) }) else { throw invalid() }
            virtualRanges.append(virtualRange)
            if rawSize > 0 {
                guard rawOffset >= headerSize, rawOffset % fileAlignment == 0,
                      rawSize % fileAlignment == 0, rawOffset <= UInt64(byteCount),
                      rawSize <= UInt64(byteCount) - rawOffset else { throw invalid() }
                let rawRange = rawOffset..<(rawOffset + rawSize)
                guard rawRanges.allSatisfy({ !$0.overlaps(rawRange) }) else { throw invalid() }
                rawRanges.append(rawRange)
                if flags & 0x2000_0000 != 0, entryPoint >= virtualAddress,
                   entryPoint - virtualAddress < min(mappedSize, rawSize) {
                    executableEntryPoint = true
                }
            }
        }
        guard executableEntryPoint else { throw invalid() }
    }

    private static func isPowerOfTwo(_ value: UInt64) -> Bool { value != 0 && value & (value - 1) == 0 }

    private static func integer(_ bytes: [UInt8], at offset: Int, count: Int) -> UInt64 {
        (0..<count).reduce(0) { $0 | UInt64(bytes[offset + $1]) << (8 * $1) }
    }

    private static func sha256(
        _ descriptor: Int32, byteCount: Int64, interruptionCheck: @Sendable () throws -> Void
    ) throws -> String {
        var hasher = SHA256()
        var offset: UInt64 = 0
        while offset < UInt64(byteCount) {
            try interruptionCheck()
            let count = Int(min(1_024 * 1_024, UInt64(byteCount) - offset))
            let bytes = try read(descriptor, offset: offset, count: count, interruptionCheck: interruptionCheck)
            hasher.update(data: Data(bytes))
            offset += UInt64(count)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func read(
        _ descriptor: Int32, offset: UInt64, count: Int,
        interruptionCheck: @Sendable () throws -> Void
    ) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        var complete = 0
        while complete < count {
            try interruptionCheck()
            let result = bytes.withUnsafeMutableBytes {
                Darwin.pread(descriptor, $0.baseAddress!.advanced(by: complete), count - complete,
                             off_t(offset + UInt64(complete)))
            }
            if result < 0, errno == EINTR { continue }
            guard result > 0 else { throw WindowsMediaInspectionError.unreadableMedia }
            complete += result
        }
        return bytes
    }

    private static func unchanged(_ before: stat, _ after: stat) -> Bool {
        before.st_dev == after.st_dev && before.st_ino == after.st_ino
            && before.st_mode == after.st_mode && before.st_size == after.st_size
            && before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec
            && before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec
            && before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec
            && before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
    }

    private struct MediaDirectory {
        let descriptor: Int32
        let root: URL
        let initial: stat

        init(root: URL) throws {
            guard root.isFileURL, !root.path.utf8.contains(0) else {
                throw WindowsMediaInspectionError.unsafePath("media root")
            }
            self.root = root.standardizedFileURL
            descriptor = Darwin.open(self.root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
            guard descriptor >= 0 else { throw WindowsMediaInspectionError.unsafePath("media root") }
            var metadata = stat()
            guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR else {
                Darwin.close(descriptor)
                throw WindowsMediaInspectionError.unsafePath("media root")
            }
            initial = metadata
        }

        func close() { Darwin.close(descriptor) }

        func verifyRoot() throws {
            var current = stat()
            var named = stat()
            guard fstat(descriptor, &current) == 0, lstat(root.path, &named) == 0,
                  WindowsMediaInspector.unchanged(initial, current),
                  WindowsMediaInspector.unchanged(initial, named) else {
                throw WindowsMediaInspectionError.mediaChanged
            }
        }

        func fileExists(_ path: String) throws -> Bool {
            do {
                return try withFile(path, maximumBytes: Int64.max) { _, _ in true }
            } catch WindowsMediaInspectionError.missingRequiredFile {
                return false
            }
        }

        func withFile<Result>(
            _ path: String, maximumBytes: Int64, operation: (Int32, stat) throws -> Result
        ) throws -> Result {
            let components = try ManagedRelativePath(path).components
            var parent = descriptor
            var ownedParent: Int32?
            defer { if let ownedParent { Darwin.close(ownedParent) } }
            for component in components.dropLast() {
                let next = openat(parent, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
                guard next >= 0 else { throw pathError(path) }
                if let ownedParent { Darwin.close(ownedParent) }
                ownedParent = next
                parent = next
            }
            let file = openat(parent, components.last!, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
            guard file >= 0 else { throw pathError(path) }
            defer { Darwin.close(file) }
            var before = stat()
            guard fstat(file, &before) == 0 else { throw WindowsMediaInspectionError.unreadableMedia }
            guard before.st_mode & S_IFMT == S_IFREG, before.st_size > 0 else {
                throw WindowsMediaInspectionError.unsafePath(path)
            }
            guard before.st_size <= maximumBytes else {
                throw WindowsMediaInspectionError.inspectionLimitExceeded(path)
            }
            let result = try operation(file, before)
            var after = stat()
            guard fstat(file, &after) == 0, WindowsMediaInspector.unchanged(before, after) else {
                throw WindowsMediaInspectionError.mediaChanged
            }
            return result
        }

        private func pathError(_ path: String) -> WindowsMediaInspectionError {
            switch errno {
            case ENOENT: .missingRequiredFile(path)
            case ELOOP, ENOTDIR: .unsafePath(path)
            default: .unreadableMedia
            }
        }
    }
}
