import Foundation
import Testing
@testable import PXECore
@testable import PXEServiceKit

@Suite("Unattended Install Tests")
struct UnattendedInstallTests {
    @Test("Test Unattended Payload Serialization")
    func testPayloadSerialization() throws {
        let config = NoCloudUbuntuAutoinstall(
            locale: "en_GB.UTF-8",
            keyboard: "uk",
            timezone: "Europe/London",
            storageIntent: .wipeAllAndInstall,
            users: [],
            additionalPackages: []
        )
        let payload = UnattendedInstallPayload.ubuntuNoCloud(config)
        
        let userData = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "user-data"))
        let userDataString = try #require(String(data: userData, encoding: .utf8))
        
        #expect(userDataString.hasPrefix("#cloud-config"))
        #expect(userDataString.contains("autoinstall:"))
        #expect(userDataString.contains("layout: uk"))
        #expect(userDataString.contains("locale: en_GB.UTF-8"))
        
        let metaData = try #require(UnattendedPayloadSerializer.serialize(payload: payload, file: "meta-data"))
        let metaDataString = try #require(String(data: metaData, encoding: .utf8))
        #expect(metaDataString == "instance-id: pxe-session\n")
    }
    
    @Test("Test UnattendedSessionManager Disk Storage")
    func testSessionManagerStorage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        
        let manager = UnattendedSessionManager()
        let config = NoCloudUbuntuAutoinstall()
        let payload = UnattendedInstallPayload.ubuntuNoCloud(config)
        
        let bundle = UnattendedInstallBundle(id: UUID(), payload: payload, expirySeconds: 3600)
        try manager.registerSession(bundle, libraryRoot: root)
        
        let sessionDir = root.appendingPathComponent("Unattended").appendingPathComponent(bundle.id.uuidString)
        #expect(FileManager.default.fileExists(atPath: sessionDir.appendingPathComponent("user-data").path))
        #expect(FileManager.default.fileExists(atPath: sessionDir.appendingPathComponent("meta-data").path))
        
        // Ensure revocation removes files
        manager.revokeSession(id: bundle.id, libraryRoot: root)
        #expect(!FileManager.default.fileExists(atPath: sessionDir.path))
    }
}
