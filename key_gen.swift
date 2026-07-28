import Foundation
import CryptoKit
@testable import PXECore

// We will compile this small script to generate the keys and the signed pack.
let privateKey = Curve25519.Signing.PrivateKey()
let publicKey = privateKey.publicKey
let privateKeyBase64 = privateKey.rawRepresentation.base64EncodedString()
let publicKeyBase64 = publicKey.rawRepresentation.base64EncodedString()

print("Private Key: \(privateKeyBase64)")
print("Public Key: \(publicKeyBase64)")
