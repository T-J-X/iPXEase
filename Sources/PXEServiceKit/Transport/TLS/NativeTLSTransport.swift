import CryptoKit
import Foundation
import Network
import Security

public enum NativeTLSTransportError: Error, LocalizedError, Equatable, Sendable {
    case invalidFingerprint
    case identityUnavailable
    case certificateUnavailable
    case trustRejected
    case pinMismatch

    public var errorDescription: String? {
        switch self {
        case .invalidFingerprint: "The TLS certificate pin is not a canonical lowercase SHA-256 value."
        case .identityUnavailable: "The native TLS server identity is unavailable from the macOS Keychain."
        case .certificateUnavailable: "The native TLS identity has no leaf certificate."
        case .trustRejected: "The peer certificate chain did not pass the macOS trust evaluation."
        case .pinMismatch: "The trusted peer certificate does not match the configured SHA-256 pin."
        }
    }
}

public struct NativeTLSCertificatePin: Codable, Hashable, Sendable {
    public let sha256: String

    public init(sha256: String) throws {
        guard sha256.utf8.count == 64,
              sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            throw NativeTLSTransportError.invalidFingerprint
        }
        self.sha256 = sha256
    }
}

/// A Security.framework identity wrapper used to configure Network.framework.
/// Private-key operations remain inside the Keychain/Security stack.
public final class NativeTLSServerIdentity: @unchecked Sendable {
    fileprivate let identity: SecIdentity
    public let leafCertificatePin: NativeTLSCertificatePin

    public init(identity: SecIdentity) throws {
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess,
              let certificate else {
            throw NativeTLSTransportError.certificateUnavailable
        }
        self.identity = identity
        leafCertificatePin = try NativeTLSCertificatePin(
            sha256: Self.fingerprint(of: certificate)
        )
    }

    private static func fingerprint(of certificate: SecCertificate) -> String {
        let data = SecCertificateCopyData(certificate) as Data
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum NativeTLSIdentityLoader {
    /// Resolves a Keychain identity from an opaque persistent reference. PXEase
    /// does not export or serialize the private key.
    public static func load(persistentReference: Data) throws -> NativeTLSServerIdentity {
        let query: [CFString: Any] = [
            kSecClass: kSecClassIdentity,
            kSecValuePersistentRef: persistentReference,
            kSecReturnRef: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let identity = item as! SecIdentity? else {
            throw NativeTLSTransportError.identityUnavailable
        }
        return try NativeTLSServerIdentity(identity: identity)
    }
}

public enum NativeTLSServerParametersFactory {
    /// Produces TLS-over-TCP parameters backed exclusively by Apple's native
    /// Network and Security frameworks. This does not enable HTTPS by itself;
    /// the caller must bind an NWListener and retain a qualification receipt.
    public static func make(identity: NativeTLSServerIdentity) throws -> NWParameters {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(
            tls.securityProtocolOptions,
            .TLSv12
        )
        sec_protocol_options_set_max_tls_protocol_version(
            tls.securityProtocolOptions,
            .TLSv13
        )
        guard let nativeIdentity = sec_identity_create(identity.identity) else {
            throw NativeTLSTransportError.identityUnavailable
        }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, nativeIdentity)
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        parameters.includePeerToPeer = false
        return parameters
    }
}

public enum NativeTLSCertificatePinValidator {
    public static func validate(
        trust: SecTrust,
        expectedPin: NativeTLSCertificatePin
    ) throws {
        guard SecTrustEvaluateWithError(trust, nil) else {
            throw NativeTLSTransportError.trustRejected
        }
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            throw NativeTLSTransportError.certificateUnavailable
        }
        let data = SecCertificateCopyData(leaf) as Data
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard constantTimeEqual(actual, expectedPin.sha256) else {
            throw NativeTLSTransportError.pinMismatch
        }
    }

    private static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let lhsBytes = Array(lhs.utf8)
        let rhsBytes = Array(rhs.utf8)
        guard lhsBytes.count == rhsBytes.count else { return false }
        return zip(lhsBytes, rhsBytes).reduce(UInt8(0)) { partial, pair in
            partial | (pair.0 ^ pair.1)
        } == 0
    }
}
