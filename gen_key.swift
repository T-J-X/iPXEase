import Foundation
import CryptoKit

let privateKey = Curve25519.Signing.PrivateKey()
let publicKey = privateKey.publicKey
print("Private: \(privateKey.rawRepresentation.base64EncodedString())")
print("Public: \(publicKey.rawRepresentation.base64EncodedString())")
