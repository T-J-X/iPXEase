import CryptoKit
import Darwin
import Foundation
import PXECore

/// The result of inspecting a user-selected Windows driver source. This is an
/// inventory-only primitive: it never executes an executable, mutates an ISO,
/// or makes a boot/publication claim.
public struct WindowsDriverSourceInspection: Codable, Equatable, Sendable {
    public enum SourceKind: String, Codable, CaseIterable, Sendable {
        case extractedDirectory
        case selfExtractingExecutable
    }

    public enum Disposition: String, Codable, CaseIterable, Sendable {
        case inventoryReady
        case requiresExtraction
        case noDriverINF
    }

    public struct INFRecord: Codable, Equatable, Sendable, Identifiable {
        public var id: String { relativePath }
        public var relativePath: String
        public var provider: String?
        public var className: String?
        public var driverVersion: String?
        public var architectures: Set<PXECore.MachineArchitecture>
        public var hardwareIDs: [String]
        public var payloadRelativePaths: [String]
        public var catalogRelativePath: String?

        public init(
            relativePath: String,
            provider: String? = nil,
            className: String? = nil,
            driverVersion: String? = nil,
            architectures: Set<PXECore.MachineArchitecture> = [],
            hardwareIDs: [String] = [],
            payloadRelativePaths: [String] = [],
            catalogRelativePath: String? = nil
        ) {
            self.relativePath = relativePath
            self.provider = provider
            self.className = className
            self.driverVersion = driverVersion
            self.architectures = architectures
            self.hardwareIDs = hardwareIDs
            self.payloadRelativePaths = payloadRelativePaths
            self.catalogRelativePath = catalogRelativePath
        }
    }

    public var sourceKind: SourceKind
    public var sourceName: String
    public var sourceSHA256: String
    public var sourceByteCount: Int64
    public var disposition: Disposition
    public var records: [INFRecord]

    public init(
        sourceKind: SourceKind,
        sourceName: String,
        sourceSHA256: String,
        sourceByteCount: Int64,
        disposition: Disposition,
        records: [INFRecord] = []
    ) {
        self.sourceKind = sourceKind
        self.sourceName = sourceName
        self.sourceSHA256 = sourceSHA256
        self.sourceByteCount = sourceByteCount
        self.disposition = disposition
        self.records = records
    }

    /// Converts the bounded inventory into a persistable review record. The
    /// display hint is presentation-only; no bookmark or absolute-path
    /// authority crosses into the catalog.
    public func reviewRecord(
        displayHint: String,
        id: UUID = UUID(),
        inspectedAt: Date? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        revision: UInt64 = 1
    ) -> PXECore.WindowsDriverSourceRecord {
        PXECore.WindowsDriverSourceRecord(
            id: id,
            sourceKind: sourceKind == .extractedDirectory ? .extractedDirectory : .selfExtractingExecutable,
            sourceName: sourceName,
            displayHint: displayHint,
            sourceSHA256: sourceSHA256,
            sourceByteCount: sourceByteCount,
            disposition: disposition == .inventoryReady
                ? .inventoryReady
                : disposition == .requiresExtraction ? .requiresExtraction : .noDriverINF,
            infRecordCount: records.count,
            executableRecordCount: sourceKind == .selfExtractingExecutable ? 1 : 0,
            architectureCount: Set(records.flatMap { $0.architectures }).count,
            hardwareIDCount: Set(records.flatMap(\.hardwareIDs).map(Self.normalizedHardwareID)).count,
            inspectedAt: inspectedAt,
            createdAt: createdAt,
            updatedAt: updatedAt,
            revision: revision
        )
    }

    private static func normalizedHardwareID(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

/// A deterministic review plan for a target WinPE architecture and device set.
/// This is intentionally not an injection or publication authorization.
public struct WindowsDriverSelectionPlan: Codable, Equatable, Sendable {
    public enum BlockReason: String, Codable, CaseIterable, Sendable {
        case sourceRequiresExtraction
        case noDriverINF
        case noMatchingArchitecture
        case noMatchingHardwareID
    }

    public var sourceSHA256: String
    public var targetArchitecture: PXECore.MachineArchitecture
    public var requestedHardwareIDs: [String]
    public var matchingRecords: [WindowsDriverSourceInspection.INFRecord]
    public var unmatchedHardwareIDs: [String]
    public var blockReason: BlockReason?

    public var isReadyForReview: Bool {
        blockReason == nil && !matchingRecords.isEmpty && unmatchedHardwareIDs.isEmpty
    }
}

public enum WindowsDriverInventoryError: Error, LocalizedError, Equatable, Sendable {
    case invalidSource
    case sourceTooLarge
    case tooManyINFRecords
    case malformedExecutable
    case malformedINF
    case pathCollision
    case missingPayload(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSource: "The Windows driver source is not a safe regular directory or executable."
        case .sourceTooLarge: "The Windows driver source exceeds the bounded inspection size."
        case .tooManyINFRecords: "The Windows driver source contains too many INF records."
        case .malformedExecutable: "The Windows driver executable has no valid PE header."
        case .malformedINF: "The Windows driver INF is malformed or lacks a bounded hardware/architecture declaration."
        case .pathCollision: "The Windows driver source contains case-colliding paths."
        case .missingPayload(let path): "The Windows driver INF references a missing payload: \(path)."
        }
    }
}

public enum WindowsDriverInventory {
    public static let maximumINFRecords = 1_024
    public static let maximumINFBytes = 512 * 1_024
    public static let maximumSourceBytes: Int64 = 4 * 1_024 * 1_024 * 1_024
    private static let chunkSize = 1 * 1_024 * 1_024

    public static func inspect(url: URL) throws -> WindowsDriverSourceInspection {
        guard url.isFileURL, url.standardizedFileURL.path.hasPrefix("/") else {
            throw WindowsDriverInventoryError.invalidSource
        }
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT != S_IFLNK else {
            throw WindowsDriverInventoryError.invalidSource
        }
        switch metadata.st_mode & S_IFMT {
        case S_IFDIR:
            return try inspectDirectory(url.standardizedFileURL)
        case S_IFREG:
            return try inspectExecutable(url.standardizedFileURL)
        default:
            throw WindowsDriverInventoryError.invalidSource
        }
    }

    /// Matches already-inventoried INF metadata to a target architecture and
    /// optional hardware IDs. The returned plan is suitable for user review
    /// only; a separate qualified WinPE pipeline must authorize extraction and
    /// injection.
    public static func planSelection(
        from inspection: WindowsDriverSourceInspection,
        targetArchitecture: PXECore.MachineArchitecture,
        hardwareIDs: [String] = []
    ) -> WindowsDriverSelectionPlan {
        let requested = Array(Set(hardwareIDs.map(normalizeHardwareID).filter { !$0.isEmpty })).sorted()
        guard inspection.disposition == .inventoryReady else {
            return WindowsDriverSelectionPlan(
                sourceSHA256: inspection.sourceSHA256,
                targetArchitecture: targetArchitecture,
                requestedHardwareIDs: requested,
                matchingRecords: [],
                unmatchedHardwareIDs: requested,
                blockReason: inspection.disposition == .requiresExtraction
                    ? .sourceRequiresExtraction
                    : .noDriverINF
            )
        }

        let architectureMatches = inspection.records.filter {
            $0.architectures.contains(targetArchitecture)
        }
        guard !architectureMatches.isEmpty else {
            return WindowsDriverSelectionPlan(
                sourceSHA256: inspection.sourceSHA256,
                targetArchitecture: targetArchitecture,
                requestedHardwareIDs: requested,
                matchingRecords: [],
                unmatchedHardwareIDs: requested,
                blockReason: .noMatchingArchitecture
            )
        }

        guard !requested.isEmpty else {
            return WindowsDriverSelectionPlan(
                sourceSHA256: inspection.sourceSHA256,
                targetArchitecture: targetArchitecture,
                requestedHardwareIDs: [],
                matchingRecords: architectureMatches,
                unmatchedHardwareIDs: [],
                blockReason: nil
            )
        }

        let matching = architectureMatches.filter { record in
            let recordIDs = Set(record.hardwareIDs.map(normalizeHardwareID))
            return !recordIDs.isDisjoint(with: requested)
        }
        let covered = Set(matching.flatMap { $0.hardwareIDs.map(normalizeHardwareID) })
        let unmatched = requested.filter { !covered.contains($0) }
        return WindowsDriverSelectionPlan(
            sourceSHA256: inspection.sourceSHA256,
            targetArchitecture: targetArchitecture,
            requestedHardwareIDs: requested,
            matchingRecords: matching,
            unmatchedHardwareIDs: unmatched,
            blockReason: matching.isEmpty || !unmatched.isEmpty ? .noMatchingHardwareID : nil
        )
    }

    /// Selects already worker-verified package records for one target. This is
    /// a review calculation only: it never copies a source, mounts a share, or
    /// mutates a WIM. Matching is exact on normalized hardware ID, architecture,
    /// OS constraint, delivery mode, and install phase.
    public static func selectPackages(
        _ packages: [PXECore.WindowsDriverPackageRecord],
        target: PXECore.WindowsDriverTargetInventory,
        deliveryMode: PXECore.WindowsDriverDeliveryMode,
        phase: PXECore.WindowsDriverInstallPhase
    ) -> PXECore.WindowsDriverPackageSelection {
        let requested = Array(Set(target.hardwareIDs.map(normalizeHardwareID).filter { !$0.isEmpty })).sorted()
        guard target.architecture != .unknown, !target.operatingSystem.isEmpty else {
            return .init(target: target, packages: [], missingHardwareIDs: requested, blockReason: "The target architecture or operating system is unspecified.")
        }
        let eligible = packages.filter { package in
            guard package.architecture == target.architecture,
                  package.deliveryModes.contains(deliveryMode),
                  package.installPhases.contains(phase),
                  package.decoratedOSConstraints.contains(where: { constraint in
                      constraint == "*" || constraint.caseInsensitiveCompare(target.operatingSystem) == .orderedSame
                  }) else { return false }
            return package.hardwareIDs.contains { candidate in
                requested.contains(normalizeHardwareID(candidate))
            }
        }
        do {
            for package in eligible { try package.validateForQualification() }
        } catch {
            return .init(target: target, packages: [], missingHardwareIDs: requested, blockReason: error.localizedDescription)
        }
        let covered = Set(eligible.flatMap { $0.hardwareIDs.map(normalizeHardwareID) })
        let missing = requested.filter { !covered.contains($0) }
        return .init(
            target: target,
            packages: eligible.sorted { $0.infRelativePath < $1.infRelativePath },
            missingHardwareIDs: missing,
            blockReason: missing.isEmpty ? nil : "No exact compatible verified package covers every requested hardware ID."
        )
    }

    private static func inspectDirectory(_ root: URL) throws -> WindowsDriverSourceInspection {
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: canonicalRoot,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            throw WindowsDriverInventoryError.invalidSource
        }

        var files: [(relativePath: String, url: URL, byteCount: Int64)] = []
        var allRelativePaths = Set<String>()
        var normalizedRelativePaths = Set<String>()
        var totalBytes: Int64 = 0
        while let item = enumerator.nextObject() as? URL {
            let values = try item.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true {
                throw WindowsDriverInventoryError.invalidSource
            }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else {
                throw WindowsDriverInventoryError.invalidSource
            }
            let relative = item.resolvingSymlinksInPath().path
                .replacingOccurrences(of: canonicalRoot.path + "/", with: "")
            guard !relative.isEmpty,
                  !relative.contains("\0"),
                  relative.count <= 512,
                  !relative.split(separator: "/").contains(where: { $0 == ".." || $0.isEmpty }) else {
                throw WindowsDriverInventoryError.invalidSource
            }
            guard allRelativePaths.insert(relative).inserted,
                  normalizedRelativePaths.insert(relative.lowercased()).inserted else {
                throw WindowsDriverInventoryError.pathCollision
            }
            guard let fileSize = values.fileSize, fileSize >= 0 else {
                throw WindowsDriverInventoryError.invalidSource
            }
            totalBytes += Int64(fileSize)
            guard totalBytes <= maximumSourceBytes else {
                throw WindowsDriverInventoryError.sourceTooLarge
            }
            guard item.pathExtension.caseInsensitiveCompare("inf") == .orderedSame else { continue }
            guard Int64(fileSize) <= Int64(maximumINFBytes) else {
                throw WindowsDriverInventoryError.sourceTooLarge
            }
            files.append((relative, item, Int64(fileSize)))
            guard files.count <= maximumINFRecords else {
                throw WindowsDriverInventoryError.tooManyINFRecords
            }
        }

        files.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        var records: [WindowsDriverSourceInspection.INFRecord] = []
        var hasher = SHA256()
        var hashedBytes: Int64 = 0
        for file in files {
            let data = try Data(contentsOf: file.url, options: .mappedIfSafe)
            guard data.count == file.byteCount, data.count <= maximumINFBytes else {
                throw WindowsDriverInventoryError.sourceTooLarge
            }
            hasher.update(data: Data(file.relativePath.utf8))
            hasher.update(data: Data([0]))
            hasher.update(data: data)
            hashedBytes += file.byteCount
            records.append(try parseINF(
                data: data,
                relativePath: file.relativePath,
                availablePaths: allRelativePaths
            ))
        }

        return WindowsDriverSourceInspection(
            sourceKind: .extractedDirectory,
            sourceName: canonicalRoot.lastPathComponent,
            sourceSHA256: hex(hasher.finalize()),
            sourceByteCount: hashedBytes,
            disposition: records.isEmpty ? .noDriverINF : .inventoryReady,
            records: records
        )
    }

    private static func inspectExecutable(_ url: URL) throws -> WindowsDriverSourceInspection {
        guard url.pathExtension.caseInsensitiveCompare("exe") == .orderedSame else {
            throw WindowsDriverInventoryError.invalidSource
        }
        let byteCount = try fileByteCount(url)
        guard byteCount > 0, byteCount <= maximumSourceBytes else {
            throw WindowsDriverInventoryError.sourceTooLarge
        }
        let header = try readPrefix(url, count: 4_096)
        guard header.count >= 0x40,
              header[0] == 0x4D, header[1] == 0x5A else {
            throw WindowsDriverInventoryError.malformedExecutable
        }
        let peOffset = Int(readUInt32LE(header, offset: 0x3C))
        guard peOffset >= 0,
              peOffset + 6 <= header.count,
              header[peOffset] == 0x50,
              header[peOffset + 1] == 0x45,
              header[peOffset + 2] == 0,
              header[peOffset + 3] == 0 else {
            throw WindowsDriverInventoryError.malformedExecutable
        }
        _ = readUInt16LE(header, offset: peOffset + 4)
        return WindowsDriverSourceInspection(
            sourceKind: .selfExtractingExecutable,
            sourceName: url.lastPathComponent,
            sourceSHA256: try sha256(url),
            sourceByteCount: byteCount,
            disposition: .requiresExtraction
        )
    }

    private static func parseINF(
        data: Data,
        relativePath: String,
        availablePaths: Set<String>
    ) throws -> WindowsDriverSourceInspection.INFRecord {
        let isUTF16LE = data.starts(with: [0xFF, 0xFE])
            || (data.count >= 2 && data.dropFirst().contains(0))
        let text = ((isUTF16LE
            ? String(data: data, encoding: .utf16LittleEndian)
            : String(data: data, encoding: .utf8))
            ?? String(data: data, encoding: .utf16LittleEndian)
            ?? "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        guard !text.isEmpty else { throw WindowsDriverInventoryError.malformedINF }
        var section = ""
        var sawVersion = false
        var sawManufacturer = false
        var provider: String?
        var className: String?
        var driverVersion: String?
        var catalogRelativePath: String?
        var architectures = Set<PXECore.MachineArchitecture>()
        var hardwareIDs = Set<String>()
        var copyFileSections = Set<String>()
        var payloadNames = Set<String>()
        var copyRows: [String: [String]] = [:]

        for rawLine in text.components(separatedBy: .newlines) {
            let line = WindowsDriverINFFields.content(rawLine)
            guard !line.isEmpty else { continue }
            if line.first == "[", line.last == "]" {
                section = String(line.dropFirst().dropLast()).lowercased()
                if section == "version" { sawVersion = true }
                if section == "manufacturer" { sawManufacturer = true }
                if section.contains("arm64") { architectures.insert(.arm64) }
                if section.contains("amd64") || section.contains("ntamd64") {
                    architectures.insert(.x86_64)
                }
                continue
            }
            let parts = WindowsDriverINFFields.split(line[...], on: "=", limit: 1)
            if parts.count == 2,
               parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "copyfiles" {
                for token in WindowsDriverINFFields.split(parts[1], on: ",") {
                    guard let entry = WindowsDriverINFFields.reference(token) else {
                        throw WindowsDriverInventoryError.malformedINF
                    }
                    if entry.direct { payloadNames.insert(entry.name) }
                    else { copyFileSections.insert(entry.name.lowercased()) }
                }
            }
            if section == "version", parts.count == 2 {
                let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
                let value = parts[1].trimmingCharacters(in: .whitespaces)
                if key == "provider" { provider = value }
                if key == "class" { className = value }
                if key == "driverver" { driverVersion = value }
                if key == "catalogfile" {
                    catalogRelativePath = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
            }
            if parts.count == 1 {
                copyRows[section, default: []].append(line)
            }
            for token in line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," || $0 == ";" }) {
                let candidate = token.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                let upper = candidate.uppercased()
                let prefixes = ["PCI\\VEN_", "USB\\VID_", "ACPI\\", "HDAUDIO\\", "SCSI\\", "ROOT\\"]
                guard prefixes.contains(where: { upper.hasPrefix($0) }) else { continue }
                guard candidate.count <= 160 else { continue }
                hardwareIDs.insert(candidate)
            }
        }
        guard sawVersion, sawManufacturer,
              !architectures.isEmpty, !hardwareIDs.isEmpty else {
            throw WindowsDriverInventoryError.malformedINF
        }
        // Lists can precede CopyFiles. Inventory checks local rows only.
        // Flat delivery additionally requires every list to resolve here.
        for name in copyFileSections {
            for row in copyRows[name] ?? [] {
                guard let copy = WindowsDriverINFFields.copyRow(row) else {
                    throw WindowsDriverInventoryError.malformedINF
                }
                payloadNames.insert(copy.source)
            }
        }
        let rawDirectory = (relativePath as NSString).deletingLastPathComponent
        let directory = rawDirectory == "." || rawDirectory == "/" ? "" : rawDirectory
        let availableKeys = Set(availablePaths.map(relativePathKey))
        let payloadRelativePaths = payloadNames.map { payload in
            payload.contains("/") || directory.isEmpty ? payload : "\(directory)/\(payload)"
        }.sorted()
        for payload in payloadRelativePaths {
            guard availableKeys.contains(relativePathKey(payload)) else {
                throw WindowsDriverInventoryError.missingPayload(payload)
            }
        }
        let resolvedCatalogRelativePath: String?
        if let catalogRelativePath {
            let catalog = catalogRelativePath.contains("/") || directory.isEmpty
                ? catalogRelativePath
                : "\(directory)/\(catalogRelativePath)"
            guard availableKeys.contains(relativePathKey(catalog)) else {
                throw WindowsDriverInventoryError.missingPayload(catalog)
            }
            resolvedCatalogRelativePath = catalog
        } else {
            resolvedCatalogRelativePath = nil
        }
        return .init(
            relativePath: relativePath,
            provider: provider,
            className: className,
            driverVersion: driverVersion,
            architectures: architectures,
            hardwareIDs: hardwareIDs.sorted(),
            payloadRelativePaths: payloadRelativePaths,
            catalogRelativePath: resolvedCatalogRelativePath
        )
    }

    private static func normalizeHardwareID(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func relativePathKey(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .filter { $0 != "." }
            .joined(separator: "/")
            .lowercased()
    }

    private static func fileByteCount(_ url: URL) throws -> Int64 {
        var metadata = stat()
        guard lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_size >= 0 else {
            throw WindowsDriverInventoryError.invalidSource
        }
        return Int64(metadata.st_size)
    }

    private static func readPrefix(_ url: URL, count: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: count) ?? Data()
    }

    private static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: chunkSize) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hex(hasher.finalize())
    }

    private static func readUInt16LE(_ data: Data, offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// Separators inside a quoted INF name are literal. Inventory and flat
/// delivery must agree on the names before applying their own path rules.
enum WindowsDriverINFFields {
    static func split(_ value: Substring, on separator: Character, limit: Int = .max) -> [Substring] {
        var quoted = false
        return value.split(maxSplits: limit, omittingEmptySubsequences: false) { character in
            if character == "\"" { quoted.toggle() }
            return !quoted && character == separator
        }
    }

    static func content(_ line: String) -> String {
        split(line[...], on: ";", limit: 1)[0].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func name(_ field: Substring) -> String? {
        let value = field.trimmingCharacters(in: .whitespaces)
        guard value.contains("\"") else { return value }
        guard value.count >= 2, value.first == "\"", value.last == "\"" else { return nil }
        let inner = value.dropFirst().dropLast()
        return inner.contains("\"") ? nil : String(inner)
    }

    static func reference(_ token: Substring) -> (name: String, direct: Bool)? {
        let value = token.trimmingCharacters(in: .whitespaces)
        let direct = value.first == "@"
        guard let part = name(direct ? value.dropFirst() : value[...]), !part.isEmpty else { return nil }
        if !direct && part.first == "@" {
            return part.count > 1 ? (String(part.dropFirst()), true) : nil
        }
        return (part, direct)
    }

    static func copyRow(_ line: String) -> (destination: String, source: String)? {
        let fields = split(line[...], on: ",", limit: 2)
        guard let destination = name(fields[0]), !destination.isEmpty,
              let source = name(fields.count > 1 ? fields[1] : "") else { return nil }
        return (destination, source.isEmpty ? destination : source)
    }
}
