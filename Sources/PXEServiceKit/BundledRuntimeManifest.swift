import Foundation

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

extension ThirdPartyManifest {
    static let dnsmasqRelativePath = "dnsmasq"
    private static let ipxePaths = [
        "bios": "ipxeboot/x86_64/undionly.kpxe",
        "uefiSNP": "ipxeboot/x86_64/snponly.efi",
        "uefiFull": "ipxeboot/x86_64/ipxe.efi",
        "secureBootShim": "ipxeboot/x86_64-sb/shimx64.efi",
        "secureBootSNP": "ipxeboot/x86_64-sb/snponly.efi",
        "secureBootFull": "ipxeboot/x86_64-sb/ipxe.efi",
    ]

    static func decodeBundledMetadata(from data: Data) throws -> Self {
        // JSONDecoder accepts integral floats and ignores extra keys. Check
        // raw types and fields before those distinctions are lost.
        func integer(_ value: Any?) -> Bool {
            guard let number = value as? NSNumber else { return false }
            return ["i", "s", "l", "q", "I", "S", "L", "Q"].contains(String(cString: number.objCType))
        }
        guard !data.contains(0), !data.starts(with: [0xEF, 0xBB, 0xBF]),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              integer(object["schemaVersion"]),
              let components = object["components"] as? [String: Any],
              Set(components.keys) == ["dnsmasq", "ipxe", "secureBoot", "wimboot", "windowsSMBCredentialBootstrap"],
              let bootstrap = components["windowsSMBCredentialBootstrap"] as? [String: Any],
              integer(bootstrap["protocolVersion"]) else {
            throw ServiceError.invalidConfiguration("Invalid bundled component manifest structure.")
        }
        let canonical = try JSONSerialization.data(withJSONObject: object)
        guard try fieldCount(data) == fieldCount(canonical) else {
            throw ServiceError.invalidConfiguration("The bundled component manifest contains duplicate fields.")
        }
        let manifest = try JSONDecoder().decode(Self.self, from: canonical)
        try manifest.validateBundledMetadata()
        return manifest
    }

    // Foundation collapses duplicate keys and allows trailing commas. Match
    // the standalone packaging verifier, ignoring punctuation in strings.
    private static func fieldCount(_ data: Data) throws -> Int {
        var count = 0
        var quoted = false
        var escaped = false
        var afterComma = false
        for byte in data {
            if quoted {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    quoted = false
                }
                continue
            }
            switch byte {
            case 0x09, 0x0A, 0x0D, 0x20: continue
            case UInt8(ascii: "\""): quoted = true
            case UInt8(ascii: ":"): count += 1
            case UInt8(ascii: "]"), UInt8(ascii: "}"):
                guard !afterComma else {
                    throw ServiceError.invalidConfiguration("Unexpected trailing comma in the bundled component manifest.")
                }
            default: break
            }
            afterComma = byte == UInt8(ascii: ",")
        }
        return count
    }

    /// Check the app's supported versions and signed-chain identity before
    /// resolving a URL. The locator must still verify every payload's bytes.
    func validateBundledMetadata() throws {
        guard schemaVersion == 2,
              components.dnsmasq.version == "2.93",
              components.ipxe.version == "2.0.0",
              components.ipxe.releaseURL == "https://github.com/ipxe/ipxe/releases/download/v2.0.0/ipxeboot.tar.gz",
              components.ipxe.releaseSHA256 == "01a526d4cc791fc30362259c609d6c506cc64a7bdff51b9a5eb788354e17eee1",
              components.wimboot.version == "2.9.0",
              components.wimboot.releaseURL == "https://github.com/ipxe/wimboot/releases/download/v2.9.0/wimboot",
              components.windowsSMBCredentialBootstrap.version == "0.1.0",
              components.windowsSMBCredentialBootstrap.architecture == "x86_64",
              components.windowsSMBCredentialBootstrap.protocolVersion == 1,
              components.secureBoot == .bundledIPXE200 else {
            throw ServiceError.invalidConfiguration("The bundled component manifest is unsupported.")
        }
        guard components.ipxe.artifacts[components.secureBoot.firstStage.artifactKey]?.sha256
                == components.secureBoot.firstStage.fileSHA256,
              components.ipxe.artifacts[components.secureBoot.secondStage.artifactKey]?.sha256
                == components.secureBoot.secondStage.fileSHA256,
              components.wimboot.releaseSHA256 == components.secureBoot.wimboot.fileSHA256 else {
            throw ServiceError.invalidConfiguration("The Secure Boot provenance does not bind the staged payload digests.")
        }

        // A matching digest alone does not establish which role a file fills.
        guard components.dnsmasq.binaryPath == Self.dnsmasqRelativePath,
              components.wimboot.binaryPath == "wimboot",
              components.windowsSMBCredentialBootstrap.binaryPath == "winpe/pxease-winpe-bootstrap.exe",
              components.ipxe.artifacts.mapValues(\.path) == Self.ipxePaths else {
            throw ServiceError.invalidConfiguration("The bundled payload paths do not match the runtime roles.")
        }
        let digests = [
            components.dnsmasq.binarySHA256,
            components.wimboot.releaseSHA256,
            components.windowsSMBCredentialBootstrap.binarySHA256,
        ] + components.ipxe.artifacts.values.map(\.sha256)
        guard digests.allSatisfy({ value in
            value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }) else {
            throw ServiceError.invalidConfiguration("A bundled payload is missing its canonical SHA-256 digest.")
        }
    }
}
