import CryptoKit
import Darwin
import Foundation

public struct BundledRuntimeComponents: Sendable, Equatable {
    public let dnsmasq: URL
    public let biosIPXE: URL
    public let uefiSNP: URL
    public let uefiFull: URL
    public let secureBootShim: URL
    public let secureBootSNP: URL
    public let secureBootFull: URL
    public let wimboot: URL
    public let windowsSMBCredentialBootstrap: URL
    public let secureBootProvenance: SecureBootBootstrapProvenance
}

public enum SecureBootActivationState: String, Codable, Sendable, Equatable {
    /// The bytes and signing chain are known, but PXEase has not retained
    /// compatible firmware plus complete payload evidence for this exact chain.
    case actionRequired
    case qualified
}

public struct SecureBootSignedPayloadProvenance: Codable, Sendable, Equatable {
    public var artifactKey: String
    public var fileSHA256: String
    public var authenticodeDigestSHA256: String
    public var signerSubject: String
    public var signerIssuer: String
    public var signerNotAfter: String
    public var signedAt: String
}

/// Audited provenance for the exact signed bootstrap bytes shipped in the app.
/// This is deliberately distinct from a support claim: the current Microsoft
/// UEFI CA 2011 first stage remains Action Required until Q2 proves the target
/// firmware trust database and every subsequently loaded payload.
public struct SecureBootBootstrapProvenance: Codable, Sendable, Equatable {
    public var qualificationID: String
    public var activationState: SecureBootActivationState
    public var networkBootstrapFilename: String
    public var fallbackChildFilename: String
    public var firmwareTrustAnchor: String
    public var firmwareTrustAnchorNotAfter: String
    public var firstStage: SecureBootSignedPayloadProvenance
    public var secondStage: SecureBootSignedPayloadProvenance
    public var wimboot: SecureBootSignedPayloadProvenance
    public var limitations: [String]

    public var isActivationEligible: Bool { activationState == .qualified }

    public static let bundledIPXE200 = SecureBootBootstrapProvenance(
        qualificationID: "ipxe-2.0.0-x86_64-sb-ca2011",
        activationState: .actionRequired,
        networkBootstrapFilename: "shimx64.efi",
        fallbackChildFilename: "ipxe.efi",
        firmwareTrustAnchor: "Microsoft Corporation UEFI CA 2011",
        firmwareTrustAnchorNotAfter: "2026-06-27T21:32:45Z",
        firstStage: SecureBootSignedPayloadProvenance(
            artifactKey: "secureBootShim",
            fileSHA256: "83ad71c7d4f2cf328b75b653d09bf3bea5f29bee2e67ca058f37d83c07133885",
            authenticodeDigestSHA256: "bff12745e039fb28e7dff8b4888a6d48aa7b635fc031b5af3dc6b2c242805894",
            signerSubject: "CN=Microsoft Windows UEFI Driver Publisher,O=Microsoft Corporation,L=Redmond,ST=Washington,C=US",
            signerIssuer: "CN=Microsoft Corporation UEFI CA 2011,O=Microsoft Corporation,L=Redmond,ST=Washington,C=US",
            signerNotAfter: "2026-05-15T18:47:47Z",
            signedAt: "2025-11-11T18:09:18Z"
        ),
        secondStage: SecureBootSignedPayloadProvenance(
            artifactKey: "secureBootSNP",
            fileSHA256: "b1e67c3e4a1e8708ddfd0079ad4505e3a02245acb55ee9a95437ab3c507be82a",
            authenticodeDigestSHA256: "fd4537cd2b5bcec57f3b09489d73b0ce790b31ce08682e1367a6bc79b7359ded",
            signerSubject: "CN=iPXE Secure Boot Automatic Code Signing G1A",
            signerIssuer: "CN=iPXE Secure Boot Intermediate G1A",
            signerNotAfter: "2027-01-01T15:39:26Z",
            signedAt: "2026-03-06T16:10:05Z"
        ),
        wimboot: SecureBootSignedPayloadProvenance(
            artifactKey: "wimboot",
            fileSHA256: "5f067ccdc4d084d5bf77b6c853bd0f8402dfc2b4cd1b103d358993ae97fae8e3",
            authenticodeDigestSHA256: "d2af9436c5160c4284e626fe357bf95edc567d4222f510aca9c3be1aedaeae76",
            signerSubject: "CN=Microsoft Windows UEFI Driver Publisher,O=Microsoft Corporation,L=Redmond,ST=Washington,C=US",
            signerIssuer: "CN=Microsoft Corporation UEFI CA 2011,O=Microsoft Corporation,L=Redmond,ST=Washington,C=US",
            signerNotAfter: "2026-05-15T18:47:47Z",
            signedAt: "2025-11-25T18:58:35Z"
        ),
        limitations: [
            "The first-stage firmware trust anchor is Microsoft Corporation UEFI CA 2011, which expired on 2026-06-27.",
            "Firmware db/dbx compatibility and the complete OS payload chain require retained Q2 evidence.",
            "TFTP and HTTP payload transport is intended only for the selected trusted home LAN."
        ]
    )
}

public struct ThirdPartyManifest: Codable, Sendable {
    public struct HashedPath: Codable, Sendable {
        public var path: String
        public var sha256: String
    }
    public struct DNSMasq: Codable, Sendable {
        public var version: String
        public var binaryPath: String
        public var binarySHA256: String
    }
    public struct IPXE: Codable, Sendable {
        public var version: String
        public var releaseURL: String
        public var releaseSHA256: String
        public var artifacts: [String: HashedPath]
    }
    public struct Wimboot: Codable, Sendable {
        public var version: String
        public var releaseURL: String
        public var binaryPath: String
        public var releaseSHA256: String
    }
    public struct WindowsSMBCredentialBootstrap: Codable, Sendable {
        public var version: String
        public var binaryPath: String
        public var binarySHA256: String
        public var architecture: String
        public var protocolVersion: Int
    }
    public struct Components: Codable, Sendable {
        public var dnsmasq: DNSMasq
        public var ipxe: IPXE
        public var wimboot: Wimboot
        public var windowsSMBCredentialBootstrap: WindowsSMBCredentialBootstrap
        public var secureBoot: SecureBootBootstrapProvenance
    }

    public var schemaVersion: Int
    public var components: Components
}

public actor BundledComponentLocator {
    public nonisolated static let runnerDNSMasqRelativePath = "dnsmasq"
    public nonisolated static let stagedBootstrapNames: Set<String> = [
        "undionly.kpxe",
        "snponly-unsigned.efi",
        "ipxe-unsigned.efi",
        "shimx64.efi",
        "ipxe.efi",
        "ipxe-signed.efi",
        "wimboot",
    ]

    public let thirdPartyRoot: URL
    private let runnerBootstrapTrust: RunnerBootstrapTrustContext

    public init(thirdPartyRoot: URL? = nil, bundle: Bundle = .main) throws {
        if let thirdPartyRoot {
            self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        } else if let resources = bundle.resourceURL {
            self.thirdPartyRoot = resources.appendingPathComponent("ThirdParty", isDirectory: true)
        } else {
            throw ServiceError.invalidConfiguration("The application resource directory is unavailable.")
        }
        self.runnerBootstrapTrust = .production
    }

    init(
        thirdPartyRoot: URL,
        runnerBootstrapTrust: RunnerBootstrapTrustContext
    ) {
        self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        self.runnerBootstrapTrust = runnerBootstrapTrust
    }

    /// Authenticates the enclosing application resource seal, opens the narrow
    /// dnsmasq projection and executable without following links, and installs
    /// the retained executable bytes into the fixed root-owned runner state.
    /// The privileged runner executes only the returned installed copy.
    public func installValidatedDNSMasq(in stateRoot: URL) async throws -> URL {
        guard stateRoot.standardizedFileURL
                == runnerBootstrapTrust.stateRoot.standardizedFileURL else {
            throw ServiceError.invalidConfiguration(
                "The runner executable installation root is not the fixed trusted state root."
            )
        }
        return try await RunnerBootstrapInstaller.installDNSMasq(
            thirdPartyRoot: thirdPartyRoot,
            context: runnerBootstrapTrust
        )
    }

    /// Resolves every component through the signed bundle manifest and verifies its digest before use.
    public func locateAndValidate() async throws -> BundledRuntimeComponents {
        let manifest = try decodedManifest()
        guard manifest.schemaVersion == 2,
              manifest.components.dnsmasq.version == "2.93",
              manifest.components.ipxe.version == "2.0.0",
              manifest.components.ipxe.releaseURL == "https://github.com/ipxe/ipxe/releases/download/v2.0.0/ipxeboot.tar.gz",
              manifest.components.ipxe.releaseSHA256 == "01a526d4cc791fc30362259c609d6c506cc64a7bdff51b9a5eb788354e17eee1",
              manifest.components.wimboot.version == "2.9.0",
              manifest.components.wimboot.releaseURL == "https://github.com/ipxe/wimboot/releases/download/v2.9.0/wimboot",
              manifest.components.windowsSMBCredentialBootstrap.version == "0.1.0",
              manifest.components.windowsSMBCredentialBootstrap.architecture == "x86_64",
              manifest.components.windowsSMBCredentialBootstrap.protocolVersion == 1,
              manifest.components.secureBoot == .bundledIPXE200 else {
            throw ServiceError.invalidConfiguration("The bundled component manifest is unsupported.")
        }
        guard manifest.components.ipxe.artifacts[manifest.components.secureBoot.firstStage.artifactKey]?.sha256
                == manifest.components.secureBoot.firstStage.fileSHA256,
              manifest.components.ipxe.artifacts[manifest.components.secureBoot.secondStage.artifactKey]?.sha256
                == manifest.components.secureBoot.secondStage.fileSHA256,
              manifest.components.wimboot.releaseSHA256 == manifest.components.secureBoot.wimboot.fileSHA256 else {
            throw ServiceError.invalidConfiguration("The Secure Boot provenance does not bind the staged payload digests.")
        }
        let dnsmasq = try await validatedURL(
            relativePath: manifest.components.dnsmasq.binaryPath,
            digest: manifest.components.dnsmasq.binarySHA256
        )
        let bios = try await artifact("bios", in: manifest.components.ipxe)
        let uefiSNP = try await artifact("uefiSNP", in: manifest.components.ipxe)
        let uefiFull = try await artifact("uefiFull", in: manifest.components.ipxe)
        let secureBootShim = try await artifact("secureBootShim", in: manifest.components.ipxe)
        let secureBootSNP = try await artifact("secureBootSNP", in: manifest.components.ipxe)
        let secureBootFull = try await artifact("secureBootFull", in: manifest.components.ipxe)
        let wimboot = try await validatedURL(
            relativePath: manifest.components.wimboot.binaryPath,
            digest: manifest.components.wimboot.releaseSHA256
        )
        let windowsSMBCredentialBootstrap = try await validatedURL(
            relativePath: manifest.components.windowsSMBCredentialBootstrap.binaryPath,
            digest: manifest.components.windowsSMBCredentialBootstrap.binarySHA256
        )
        return BundledRuntimeComponents(
            dnsmasq: dnsmasq,
            biosIPXE: bios,
            uefiSNP: uefiSNP,
            uefiFull: uefiFull,
            secureBootShim: secureBootShim,
            secureBootSNP: secureBootSNP,
            secureBootFull: secureBootFull,
            wimboot: wimboot,
            windowsSMBCredentialBootstrap: windowsSMBCredentialBootstrap,
            secureBootProvenance: manifest.components.secureBoot
        )
    }

    /// Explicitly stages the verified network-boot files in a managed TFTP root.
    public func stageBootstraps(
        in tftpRoot: URL,
        ownerUserID: uid_t? = nil,
        ownerGroupID: gid_t? = nil
    ) async throws {
        guard (ownerUserID == nil) == (ownerGroupID == nil) else {
            throw ServiceError.invalidConfiguration("TFTP ownership requires both a user and a group.")
        }
        let runtime = try await locateAndValidate()
        var isDirectory: ObjCBool = false
        guard tftpRoot.isFileURL,
              FileManager.default.fileExists(atPath: tftpRoot.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw ServiceError.invalidConfiguration("The TFTP staging root must already exist.")
        }
        try reclaimManagedBootstrapTemps(in: tftpRoot)
        let files: [(URL, String)] = [
            (runtime.biosIPXE, "undionly.kpxe"),
            (runtime.uefiSNP, "snponly-unsigned.efi"),
            (runtime.uefiFull, "ipxe-unsigned.efi"),
            (runtime.secureBootShim, "shimx64.efi"),
            // Upstream shimx64.efi loads a sibling named ipxe.efi. It must always be a
            // signed artifact; never stage the unsigned fallback under this name.
            (runtime.secureBootSNP, "ipxe.efi"),
            (runtime.secureBootFull, "ipxe-signed.efi"),
            (runtime.wimboot, "wimboot")
        ]
        for (source, name) in files {
            let destination = tftpRoot.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: destination.path),
               try Self.sha256Hex(of: destination) == (try Self.sha256Hex(of: source)) {
                // Idempotent staging: a sealed destination whose bytes match
                // the verified bundled component is already staged. Skipping
                // the rewrite also avoids renaming over the read-only sealed
                // file, which the app sandbox can deny.
                continue
            }
            let temporary = tftpRoot.appendingPathComponent(".\(name).\(UUID().uuidString).tmp")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try FileManager.default.copyItem(at: source, to: temporary)
            if FileManager.default.fileExists(atPath: destination.path) {
                // Replace the stale sealed file: remove first, then move. A
                // direct replaceItemAt over a sealed destination can fail
                // with EACCES under the app sandbox.
                try FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporary, to: destination)
            } else {
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o440], ofItemAtPath: destination.path)
            if let ownerUserID, let ownerGroupID,
               chown(destination.path, ownerUserID, ownerGroupID) != 0 {
                throw ServiceError.commandFailed(
                    executable: "chown",
                    status: Int32(errno),
                    message: "Could not assign secure TFTP ownership for \(name)."
                )
            }
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o710], ofItemAtPath: tftpRoot.path)
    }

    private static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func reclaimManagedBootstrapTemps(in root: URL) throws {
        let contents = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil,
            options: []
        )
        for url in contents where url.lastPathComponent.hasPrefix(".") && url.lastPathComponent.hasSuffix(".tmp") {
            let body = String(url.lastPathComponent.dropFirst().dropLast(4))
            guard let separator = body.lastIndex(of: "."),
                  Self.stagedBootstrapNames.contains(String(body[..<separator])),
                  UUID(uuidString: String(body[body.index(after: separator)...])) != nil else {
                continue
            }
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_uid == geteuid(),
                  metadata.st_nlink == 1 else {
                throw ServiceError.invalidConfiguration("A managed TFTP staging file is unsafe to reclaim.")
            }
            try rejectExtendedAccessControlList(at: url)
            try FileManager.default.removeItem(at: url)
        }
    }

    private func artifact(_ name: String, in component: ThirdPartyManifest.IPXE) async throws -> URL {
        guard let artifact = component.artifacts[name] else {
            throw ServiceError.invalidConfiguration("The iPXE manifest is missing \(name).")
        }
        return try await validatedURL(relativePath: artifact.path, digest: artifact.sha256)
    }

    private func decodedManifest() throws -> ThirdPartyManifest {
        let manifestURL = thirdPartyRoot.appendingPathComponent("manifest.json")
        return try JSONDecoder().decode(
            ThirdPartyManifest.self,
            from: Data(contentsOf: manifestURL)
        )
    }

    private func validatedURL(relativePath: String, digest: String) async throws -> URL {
        let resolver = try SafeAssetResolver(root: thirdPartyRoot)
        let url = try resolver.resolve(relativePath: relativePath)
        let actual = try await Self.sha256(of: url)
        guard actual.caseInsensitiveCompare(digest) == .orderedSame else {
            throw ServiceError.invalidConfiguration(
                "Digest verification failed for \(relativePath): expected \(digest), received \(actual)."
            )
        }
        return url
    }

    private nonisolated static func sha256(of url: URL) async throws -> String {
        try await Task.detached(priority: .utility) {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hasher = SHA256()
            while let data = try handle.read(upToCount: 4 * 1_024 * 1_024), !data.isEmpty {
                try Task.checkCancellation()
                hasher.update(data: data)
            }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
    }
}
