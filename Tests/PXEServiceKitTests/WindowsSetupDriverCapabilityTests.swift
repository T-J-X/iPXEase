import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Windows Setup driver capability metadata")
struct WindowsSetupDriverCapabilityTests {
    @Test("InstallDrivers requires a known supported executing boot build",
          arguments: [(nil, false), (-1, false), (10_240, false), (19_041, false),
                      (22_631, false), (26_099, false), (26_100, true), (26_300, true),
                      (Int(UInt32.max), true), (Int(UInt32.max) + 1, false)] as [(Int?, Bool)])
    func bootCapabilityHasNoInstallationFallback(bootBuild: Int?, expected: Bool) {
        let facts = metadata(bootBuild: bootBuild)
        #expect(facts.supportsSetupDriverDelivery == expected)
        #expect(facts.build == 26_300)
    }

    @Test("Older wire metadata remains unchanged and does not acquire an executing version")
    func oldWireShapeDoesNotAcquireBootFacts() throws {
        let original = metadata(bootBuild: nil)
        let data = try JSONEncoder().encode(original)
        let decodedObject = try JSONSerialization.jsonObject(with: data)
        let object = try #require(decodedObject as? [String: Any])
        #expect(object["bootBuild"] == nil)
        #expect(object["bootServicingBuild"] == nil)
        let reopened = try JSONDecoder().decode(WindowsMediaMetadata.self, from: data)
        #expect(reopened == original)
        #expect(!reopened.supportsSetupDriverDelivery)
    }

    @Test("Separate boot and installation revisions survive serialization")
    func distinctVersionFactsRoundTrip() throws {
        var original = metadata(bootBuild: 26_100)
        original.bootServicingBuild = 1_234
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(WindowsMediaMetadata.self, from: data)
        #expect(decoded == original)
        #expect(decoded.build == 26_300)
        #expect(decoded.servicingBuild == 9_457)
        #expect(decoded.bootBuild == 26_100)
        #expect(decoded.bootServicingBuild == 1_234)
    }

    private func metadata(bootBuild: Int?) -> WindowsMediaMetadata {
        WindowsMediaMetadata(
            qualificationID: "wire-compatibility-fixture", build: 26_300,
            servicingBuild: 9_457, language: "en-US", bootIndex: 2,
            editions: ["Windows 11 Enterprise"], bootBuild: bootBuild
        )
    }
}
