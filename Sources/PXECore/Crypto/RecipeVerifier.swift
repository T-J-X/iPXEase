import Foundation
import CryptoKit

public struct SignedRecipePack: Codable, Hashable, Sendable {
    public var manifestData: Data
    public var signature: Data

    public init(manifestData: Data, signature: Data) {
        self.manifestData = manifestData
        self.signature = signature
    }
}

public enum RecipeVerifierError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidSignature
    case keyDerivationFailed

    public var description: String {
        switch self {
        case .invalidSignature:
            return "Recipe pack signature is invalid or tampered with."
        case .keyDerivationFailed:
            return "Failed to derive the root of trust public key."
        }
    }
}

public enum RecipeVerifier {
    // A hardcoded root of trust public key (Ed25519 base64 encoded)
    // In a real production scenario, this would be the actual PXE Studio signing key.
    // For this implementation, we use a placeholder that can be rotated later.
    private static let embeddedRootPublicKeyBase64 = "4syIQTxLw3TAOavIdOFucphK0D+quB66c5tWROyBh48="

    public static func verify(pack: SignedRecipePack) throws -> BootRecipeManifest {
        guard let keyData = Data(base64Encoded: embeddedRootPublicKeyBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
            throw RecipeVerifierError.keyDerivationFailed
        }

        guard publicKey.isValidSignature(pack.signature, for: pack.manifestData) else {
            throw RecipeVerifierError.invalidSignature
        }

        return try RecipeManifestParser.decode(pack.manifestData)
    }

    public static func sign(manifest: BootRecipeManifest, using privateKeyBase64: String) throws -> SignedRecipePack {
        guard let keyData = Data(base64Encoded: privateKeyBase64),
              let privateKey = try? Curve25519.Signing.PrivateKey(rawRepresentation: keyData) else {
            throw RecipeVerifierError.keyDerivationFailed
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let manifestData = try encoder.encode(manifest)
        let signature = try privateKey.signature(for: manifestData)

        return SignedRecipePack(manifestData: manifestData, signature: signature)
    }
}
