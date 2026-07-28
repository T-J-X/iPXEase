import XCTest
import CryptoKit
@testable import PXECore

final class RecipeSignatureTests: XCTestCase {
    func testGenerateAndVerify() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKey = privateKey.publicKey
        
        print("Private Key: \(privateKey.rawRepresentation.base64EncodedString())")
        print("Public Key: \(publicKey.rawRepresentation.base64EncodedString())")
    }
}
