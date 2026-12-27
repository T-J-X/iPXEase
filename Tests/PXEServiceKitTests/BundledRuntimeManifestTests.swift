import Foundation
import Testing
@testable import PXEServiceKit

private final class BundledComponentTestBundleAnchor: NSObject {}

func bundledThirdPartyTestFixture() -> URL {
#if SWIFT_PACKAGE
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Resources/App/ThirdParty", isDirectory: true)
#else
    Bundle(for: BundledComponentTestBundleAnchor.self)
        .resourceURL!
        .appendingPathComponent("SourceFixtures/Resources/App/ThirdParty", isDirectory: true)
#endif
}

@Suite("Native runtime manifest metadata")
struct BundledRuntimeManifestTests {
    private func recordedManifest() throws -> ThirdPartyManifest {
        let file = bundledThirdPartyTestFixture().appendingPathComponent("manifest.json")
        return try ThirdPartyManifest.decodeBundledMetadata(from: Data(contentsOf: file))
    }

    @Test("Repository metadata matches the app's current signed-chain record without claiming firmware support")
    func recordedBindings() throws {
        let manifest = try recordedManifest()
        try manifest.validateBundledMetadata()
        #expect(manifest.components.secureBoot == .bundledIPXE200)
        #expect(!manifest.components.secureBoot.isActivationEligible)
    }

    @Test("The native decoder refuses ambiguous JSON and unknown components before resolving files")
    func ambiguousWireInput() throws {
        let baseline = try JSONEncoder().encode(recordedManifest())
        let wire = String(decoding: baseline, as: UTF8.self)
        let invalid = [
            wire.replacingOccurrences(of: #""schemaVersion":2"#, with: #""schemaVersion":2.0"#),
            wire.replacingOccurrences(of: #""protocolVersion":1"#, with: #""protocolVersion":1.0"#),
            wire.replacingOccurrences(of: #""components":{"#, with: #""components":{"extra":{},"#),
            wire.replacingOccurrences(of: #""schemaVersion":2"#, with: #""schemaVersion":2,"schemaVersion":2"#),
            String(wire.dropLast()) + ", \n}",
            "\u{FEFF}" + wire,
        ]
        for document in invalid {
            #expect(document != wire)
            #expect(throws: (any Error).self) {
                _ = try ThirdPartyManifest.decodeBundledMetadata(from: Data(document.utf8))
            }
        }
        let quoted = String(wire.dropLast()) + #", "note":"a quote \" then , ] : and , }"}"#
        _ = try ThirdPartyManifest.decodeBundledMetadata(from: Data(quoted.utf8))
    }

    @Test("Changing the trust anchor, activation state or a bound digest invalidates the manifest")
    func provenanceChanges() throws {
        let recorded = try recordedManifest()
        var changed = recorded
        changed.components.secureBoot.activationState = .qualified
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        changed = recorded
        changed.components.secureBoot.firmwareTrustAnchor = "different"
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        changed = recorded
        changed.components.ipxe.artifacts["secureBootShim"]?.sha256 = String(repeating: "0", count: 64)
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
    }

    @Test("Payload roles have fixed paths even when the replacement file has a matching digest")
    func rolePaths() throws {
        let recorded = try recordedManifest()
        var changed = recorded
        changed.components.ipxe.artifacts["uefiSNP"] = recorded.components.ipxe.artifacts["uefiFull"]
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        changed = recorded
        changed.components.ipxe.artifacts["extra"] = recorded.components.ipxe.artifacts["bios"]
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        changed = recorded
        changed.components.ipxe.artifacts["bios"] = nil
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        changed = recorded
        changed.components.windowsSMBCredentialBootstrap.binaryPath = recorded.components.wimboot.binaryPath
        changed.components.windowsSMBCredentialBootstrap.binarySHA256 = recorded.components.wimboot.releaseSHA256
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        changed = recorded
        changed.components.dnsmasq.binaryPath = "alternate/dnsmasq"
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        changed = recorded
        changed.components.wimboot.binaryPath = "other"
        #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
    }

    @Test("Malformed digest declarations fail before any file access")
    func malformedPins() throws {
        let recorded = try recordedManifest()
        for pin in ["", String(repeating: "A", count: 64), String(repeating: "g", count: 64)] {
            var changed = recorded
            changed.components.ipxe.artifacts["uefiFull"]?.sha256 = pin
            #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
            changed = recorded
            changed.components.windowsSMBCredentialBootstrap.binarySHA256 = pin
            #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
            changed = recorded
            changed.components.dnsmasq.binarySHA256 = pin
            #expect(throws: ServiceError.self) { try changed.validateBundledMetadata() }
        }
    }
}
