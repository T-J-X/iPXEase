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
        public var artifacts: [String: HashedPath]
    }
    public struct Wimboot: Codable, Sendable {
        public var version: String
        public var binaryPath: String
        public var releaseSHA256: String
    }
    public struct Components: Codable, Sendable {
        public var dnsmasq: DNSMasq
        public var ipxe: IPXE
        public var wimboot: Wimboot
    }

    public var schemaVersion: Int
    public var components: Components
}

public actor BundledComponentLocator {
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

    public init(thirdPartyRoot: URL? = nil, bundle: Bundle = .main) throws {
        if let thirdPartyRoot {
            self.thirdPartyRoot = thirdPartyRoot.standardizedFileURL
        } else if let resources = bundle.resourceURL {
            self.thirdPartyRoot = resources.appendingPathComponent("ThirdParty", isDirectory: true)
        } else {
            throw ServiceError.invalidConfiguration("The application resource directory is unavailable.")
        }
    }

    /// Resolves every component through the signed bundle manifest and verifies its digest before use.
    public func locateAndValidate() async throws -> BundledRuntimeComponents {
        let manifestURL = thirdPartyRoot.appendingPathComponent("manifest.json")
        let manifest = try JSONDecoder().decode(ThirdPartyManifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.schemaVersion == 1, manifest.components.dnsmasq.version == "2.93" else {
            throw ServiceError.invalidConfiguration("The bundled component manifest is unsupported.")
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
        return BundledRuntimeComponents(
            dnsmasq: dnsmasq,
            biosIPXE: bios,
            uefiSNP: uefiSNP,
            uefiFull: uefiFull,
            secureBootShim: secureBootShim,
            secureBootSNP: secureBootSNP,
            secureBootFull: secureBootFull,
            wimboot: wimboot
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
            let temporary = tftpRoot.appendingPathComponent(".\(name).\(UUID().uuidString).tmp")
            defer { try? FileManager.default.removeItem(at: temporary) }
            try FileManager.default.copyItem(at: source, to: temporary)
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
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

    private func validatedURL(relativePath: String, digest: String) async throws -> URL {
        let resolver = try SafeAssetResolver(root: thirdPartyRoot)
        let url = try resolver.resolve(relativePath: relativePath)
        let actual = try await Self.sha256(of: url)
        guard actual.caseInsensitiveCompare(digest) == .orderedSame else {
            throw ServiceError.invalidConfiguration("Digest verification failed for \(relativePath).")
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
