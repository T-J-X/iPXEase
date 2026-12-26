import CryptoKit
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// Read-only verification of the single archive prepared by publish-update.sh.
// Use the public key already matched to project.yml, never a key from the feed.
private enum Failure: String, Error {
    case input = "Expected regular, nonempty appcast and archive files."
    case enclosure = "Expected a single RSS update enclosure."
    case identity = "The update URL or byte length differs from the prepared archive."
    case key = "The project update public key is invalid."
    case signature = "The archive signature does not match the project update key."
}

private func readFile(_ path: String) throws -> Data {
    let attributes = try FileManager.default.attributesOfItem(atPath: path)
    guard attributes[.type] as? FileAttributeType == .typeRegular,
          let size = attributes[.size] as? NSNumber, size.int64Value > 0 else {
        throw Failure.input
    }
    return try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
}

private func verify(appcast: String, archive: String, expectedURL: String, pinnedKey: String) throws {
    guard let keyBytes = Data(base64Encoded: pinnedKey), keyBytes.count == 32,
          keyBytes.base64EncodedString() == pinnedKey,
          let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes) else {
        throw Failure.key
    }
    let xml = try readFile(appcast)
    // The generator emits UTF-8 RSS without a DTD. Reject declarations before
    // parsing, including internal entity declarations.
    guard !xml.contains(0), String(data: xml, encoding: .utf8) != nil,
          xml.range(of: Data("<!DOCTYPE".utf8)) == nil else { throw Failure.enclosure }
    let feed = try XMLDocument(data: xml, options: .nodeLoadExternalEntitiesNever)
    let enclosures = try feed.nodes(forXPath: "/rss/channel/item/enclosure")
    guard enclosures.count == 1, let enclosure = enclosures.first as? XMLElement else {
        throw Failure.enclosure
    }
    let bytes = try readFile(archive)
    guard enclosure.attribute(forName: "url")?.stringValue == expectedURL,
          enclosure.attribute(forName: "length")?.stringValue == String(bytes.count) else {
        throw Failure.identity
    }
    let signatures = try enclosure.nodes(forXPath:
        "@*[local-name()='edSignature' and namespace-uri()='http://www.andymatuschak.org/xml-namespaces/sparkle']"
    )
    guard signatures.count == 1, let encoded = signatures.first?.stringValue,
          let signature = Data(base64Encoded: encoded), signature.count == 64,
          signature.base64EncodedString() == encoded,
          key.isValidSignature(signature, for: bytes) else {
        throw Failure.signature
    }
}

private func fail(_ reason: String, code: Int32 = 65) -> Never {
    FileHandle.standardError.write(Data(("Update archive verification failed: " + reason + "\n").utf8))
    exit(code)
}

let args = CommandLine.arguments
guard args.count == 5 else {
    fail("Expected appcast path, archive path, enclosure URL and public key.", code: 64)
}
do {
    try verify(appcast: args[1], archive: args[2], expectedURL: args[3], pinnedKey: args[4])
    print("Verified the update URL, byte length and Ed25519 archive signature.")
} catch let failure as Failure {
    fail(failure.rawValue)
} catch {
    fail("Could not read the inputs or parse the appcast.")
}
