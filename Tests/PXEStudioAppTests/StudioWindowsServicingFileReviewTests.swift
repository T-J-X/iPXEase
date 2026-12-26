import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Windows servicing selected-file review", .serialized)
struct StudioWindowsServicingFileReviewTests {
    @Test("review retains the selected grant, exact digest and original bytes")
    func exactReview() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let bytes = Data("# Synthetic, not an enrolled host\nfixture.invalid ssh-ed25519 INERT-FIXTURE\n".utf8)
        let url = try fixture.write(bytes)
        var grant: StudioWindowsServicingSourceGrant? = .init(url: url)
        weak var retainedGrant = grant
        let review = try await StudioWindowsServicingReviewFiles.read(
            grant: try #require(grant), kind: .knownHosts
        )
        grant = nil

        #expect(retainedGrant != nil)
        #expect(review.grant === retainedGrant)
        #expect(review.url == url)
        #expect(review.kind == .knownHosts)
        #expect(review.byteCount == bytes.count)
        #expect(review.sha256 == Self.digest(bytes))
        #expect(review.summary.first == "Imported host-key entries: 1.")
        #expect(!review.grant.isClosed)
        #expect(try Data(contentsOf: url) == bytes)
        review.grant.close()
        review.grant.close()
        #expect(review.grant.isClosed)
        await #expect(throws: StudioWindowsServicingFileReviewError.closedGrant) {
            try await StudioWindowsServicingReviewFiles.read(grant: review.grant, kind: .knownHosts)
        }
    }

    @Test("every file kind rejects empty or oversized input", arguments: StudioWindowsServicingFileKind.allCases)
    func fileSizeBound(_ kind: StudioWindowsServicingFileKind) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        for bytes in [Data(), Data(repeating: 0x41, count: kind.maximumByteCount + 1)] {
            let url = try fixture.write(bytes)
            let grant = StudioWindowsServicingSourceGrant(url: url)
            defer { grant.close() }
            await #expect(throws: StudioWindowsServicingFileReviewError.invalidSize(maximum: kind.maximumByteCount)) {
                try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: kind)
            }
        }
    }

    @Test("inclusive byte, compatibility-row and inventory-count bounds remain usable")
    func inclusiveBounds() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let maximum = 128 * 1_024
        var hosts = Data("fixture.invalid ssh-ed25519 INERT-FIXTURE\n".utf8)
        hosts.append(Data(repeating: 0x20, count: maximum - hosts.count))
        var policy = try Self.policy(rows: (0..<8).map { Self.stackRow(build: "fixture-\($0)") })
        policy.append(Data(repeating: 0x20, count: maximum - policy.count))
        let target = WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows fixture",
                                                 hardwareIDs: (0..<256).map { "PCI\\\($0)" })
        var hardware = try JSONEncoder().encode(target)
        hardware.append(Data(repeating: 0x20, count: maximum - hardware.count))
        // Canonical outer envelope only; these are not a usable signing key.
        let der = Data([0x30, 0x82, 0x07, 0xfc]) + Data(repeating: 0x02, count: 2_044)
        let cases: [(StudioWindowsServicingFileKind, Data)] = [
            (.knownHosts, hosts), (.compatibilityPolicy, policy),
            (.hardwareInventory, hardware), (.publicKey, der),
        ]
        for (kind, bytes) in cases {
            let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(bytes))
            defer { grant.close() }
            let review = try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: kind)
            #expect(review.byteCount == kind.maximumByteCount)
            #expect(review.sha256 == Self.digest(bytes))
        }
    }

    enum UnsafeSource: CaseIterable, Sendable { case missing, directory, leafSymlink, parentSymlink, fifo }

    @Test("descriptor admission rejects links, directories, missing files and pipes", arguments: UnsafeSource.allCases)
    func unsafeSource(_ change: UnsafeSource) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let bytes = Data("fixture.invalid ssh-ed25519 INERT-FIXTURE\n".utf8)
        let actual = try fixture.write(bytes)
        let selected = fixture.root.appendingPathComponent("selected")
        let manager = FileManager.default
        switch change {
        case .missing: break
        case .directory: try manager.createDirectory(at: selected, withIntermediateDirectories: false)
        case .leafSymlink: try manager.createSymbolicLink(at: selected, withDestinationURL: actual)
        case .parentSymlink:
            let alias = fixture.root.appendingPathComponent("alias", isDirectory: true)
            try manager.createSymbolicLink(at: alias, withDestinationURL: actual.deletingLastPathComponent())
            let grant = StudioWindowsServicingSourceGrant(url: alias.appendingPathComponent(actual.lastPathComponent))
            defer { grant.close() }
            await #expect(throws: StudioWindowsServicingFileReviewError.unsafeSource) {
                try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: .knownHosts)
            }
            return
        case .fifo:
            let created = mkfifo(selected.path, 0o600)
            try #require(created == 0)
        }
        let grant = StudioWindowsServicingSourceGrant(url: selected)
        defer { grant.close() }
        await #expect(throws: StudioWindowsServicingFileReviewError.unsafeSource) {
            try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: .knownHosts)
        }
        #expect(try Data(contentsOf: actual) == bytes)
    }

    enum SourceChange: CaseIterable, Sendable { case sameSizeEdit, sameBytesReplacement, ancestorReplacement, permissionChange }

    @Test("the same descriptor and full path are sealed after reading", arguments: SourceChange.allCases)
    func changedSource(_ change: SourceChange) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let folder = fixture.root.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let url = folder.appendingPathComponent("host-keys")
        let bytes = Data("fixture.invalid ssh-ed25519 INERT-FIXTURE\n".utf8)
        try bytes.write(to: url)
        let grant = StudioWindowsServicingSourceGrant(url: url)
        defer { grant.close() }

        await #expect(throws: StudioWindowsServicingFileReviewError.sourceChanged) {
            try await StudioWindowsServicingReviewFiles.readForTesting(grant: grant, kind: .knownHosts) {
                switch change {
                case .sameSizeEdit:
                    var replacement = bytes
                    replacement[0] = UInt8(ascii: "F")
                    // Non-atomic overwrite preserves the open file's inode.
                    try replacement.write(to: url)
                case .sameBytesReplacement:
                    try FileManager.default.removeItem(at: url)
                    try bytes.write(to: url)
                case .ancestorReplacement:
                    let moved = fixture.root.appendingPathComponent("moved", isDirectory: true)
                    try FileManager.default.moveItem(at: folder, to: moved)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                    try bytes.write(to: url)
                case .permissionChange:
                    try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: url.path)
                }
            }
        }
    }

    @Test("closing or cancelling during review cannot return a reviewed file")
    func closeAndCancellation() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let url = try fixture.write(Data("fixture.invalid ssh-ed25519 INERT-FIXTURE\n".utf8))
        let closed = StudioWindowsServicingSourceGrant(url: url)
        await #expect(throws: StudioWindowsServicingFileReviewError.closedGrant) {
            try await StudioWindowsServicingReviewFiles.readForTesting(grant: closed, kind: .knownHosts) {
                closed.close()
            }
        }
        let cancelled = StudioWindowsServicingSourceGrant(url: url)
        defer { cancelled.close() }
        let read = Task {
            try await StudioWindowsServicingReviewFiles.readForTesting(grant: cancelled, kind: .knownHosts) {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { try await read.value }
        #expect(!cancelled.isClosed)
    }

    @Test("public-key review accepts raw bytes and canonical DER without proving algorithm validity")
    func publicKeyFormats() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        // Deliberately inert bytes: no key generation, signing or worker use.
        let der = Data([0x30, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x03])
        for bytes in [Data(repeating: 0x7f, count: 32), der] {
            let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(bytes))
            defer { grant.close() }
            let review = try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: .publicKey)
            #expect(review.sha256 == Self.digest(bytes))
            #expect(review.summary.last?.contains("Enrollment checks") == true)
        }
        for bytes in [Data("-----BEGIN PUBLIC KEY-----\nINERT\n-----END PUBLIC KEY-----\n".utf8),
                      Data([0x30, 0x80, 0x00, 0x00]), der + Data([0x00]), Data([0x30, 0x81, 0x01, 0x00])] {
            let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(bytes))
            defer { grant.close() }
            await #expect(throws: StudioWindowsServicingFileReviewError.self) {
                try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: .publicKey)
            }
        }
    }

    @Test("host-key review requires UTF-8 entries without claiming host trust")
    func invalidKnownHosts() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        for bytes in [Data([0xff, 0xfe]), Data("# Only a comment\n   \n".utf8), Data([0x41, 0, 0x42])] {
            let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(bytes))
            defer { grant.close() }
            await #expect(throws: StudioWindowsServicingFileReviewError.self) {
                try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: .knownHosts)
            }
        }
    }

    @Test("policy review requires actual bounded rows and preserves exact tool versions")
    func compatibilityRows() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let row = Self.stackRow()
        let bytes = try Self.policy(rows: [row])
        let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(bytes))
        defer { grant.close() }
        let review = try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: .compatibilityPolicy)
        #expect(review.sha256 == Self.digest(bytes))
        #expect(review.summary.contains { $0.contains("ADK 10.1.fixture; WinPE 10.2.fixture; DISM 10.3.fixture") })

        var wrongArchitecture = row; wrongArchitecture["targetArchitecture"] = "arm64"
        var missingDigest = row; missingDigest["patchEvidenceSHA256"] = ""
        var missingVersion = row; missingVersion["adkVersion"] = ""
        var excessiveVersion = row; excessiveVersion["winPEVersion"] = String(repeating: "a", count: 513)
        let invalid = [
            try Self.policy(rows: [row], schema: 2), try Self.policy(rows: []),
            try Self.policy(rows: [row, row]), try Self.policy(rows: (0..<9).map { Self.stackRow(build: "fixture-\($0)") }),
            try Self.policy(rows: [wrongArchitecture]), try Self.policy(rows: [missingDigest]),
            try Self.policy(rows: [missingVersion]), try Self.policy(rows: [excessiveVersion]), Data("{}".utf8),
        ]
        for data in invalid {
            let invalidGrant = StudioWindowsServicingSourceGrant(url: try fixture.write(data))
            defer { invalidGrant.close() }
            await #expect(throws: StudioWindowsServicingFileReviewError.self) {
                try await StudioWindowsServicingReviewFiles.read(grant: invalidGrant, kind: .compatibilityPolicy)
            }
        }
    }

    @Test("hardware JSON remains imported evidence and enforces architecture, labels and IDs")
    func hardwareInventory() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let valid = WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows 11 fixture", hardwareIDs: ["PCI\\VEN_8086&DEV_1234"])
        let bytes = try JSONEncoder().encode(valid)
        let grant = StudioWindowsServicingSourceGrant(url: try fixture.write(bytes))
        defer { grant.close() }
        let review = try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: .hardwareInventory)
        #expect(review.sha256 == Self.digest(bytes))
        #expect(review.summary.first == "Imported hardware evidence; no physical inspection has been performed.")
        let invalid = [
            WindowsDriverTargetInventory(architecture: .unknown, operatingSystem: "Windows", hardwareIDs: ["PCI\\X"]),
            WindowsDriverTargetInventory(architecture: .arm64, operatingSystem: "Windows", hardwareIDs: ["PCI\\X"]),
            WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "", hardwareIDs: ["PCI\\X"]),
            WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows", hardwareIDs: []),
            WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows", hardwareIDs: ["pci\\x", "PCI\\X"]),
            WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows", hardwareIDs: ["PCI X"]),
            WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows", hardwareIDs: [String(repeating: "X", count: 161)]),
            WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows", hardwareIDs: (0..<257).map { "PCI\\\($0)" }),
        ]
        for inventory in invalid {
            let invalidGrant = StudioWindowsServicingSourceGrant(url: try fixture.write(JSONEncoder().encode(inventory)))
            defer { invalidGrant.close() }
            await #expect(throws: StudioWindowsServicingFileReviewError.self) {
                try await StudioWindowsServicingReviewFiles.read(grant: invalidGrant, kind: .hardwareInventory)
            }
        }
    }

    private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func stackRow(build: String = "fixture-build") -> [String: String] {
        ["hostOSBuild": build, "hostArchitecture": "x86_64", "targetArchitecture": "x86_64",
         "adkVersion": "10.1.fixture", "winPEVersion": "10.2.fixture", "dismVersion": "10.3.fixture",
         "dismExecutableSHA256": String(repeating: "a", count: 64), "dismAPISHA256": String(repeating: "b", count: 64),
         "signToolSHA256": String(repeating: "c", count: 64), "patchEvidenceSHA256": String(repeating: "d", count: 64),
         "compatibilityReviewSHA256": String(repeating: "e", count: 64)]
    }

    private static func policy(rows: [[String: String]], schema: Int = 1) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["schemaVersion": schema, "approvedStacks": rows], options: [.sortedKeys])
    }

    private struct Fixture: Sendable {
        let root: URL

        init() throws {
            // Cocoa may normalize /private/var back to the /var alias.
            // Preserve the libc physical spelling in our owned fixture only.
            let temporaryPath = FileManager.default.temporaryDirectory.path
            guard let physicalPath = Darwin.realpath(temporaryPath, nil) else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            defer { Darwin.free(physicalPath) }
            root = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
                .appendingPathComponent("IPXease-servicing-review-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        }

        func write(_ bytes: Data) throws -> URL {
            let url = root.appendingPathComponent(UUID().uuidString)
            try bytes.write(to: url, options: [.withoutOverwriting])
            return url
        }

        func cleanup() { try? FileManager.default.removeItem(at: root) }
    }
}
