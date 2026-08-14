import XCTest
import PXECore
@testable import PXEServiceKit

final class UnattendedSessionManagerTests: XCTestCase {
    var tempDirectory: URL!
    
    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }
    
    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDirectory)
    }
    
    func testSessionRegistrationAndExpiry() async throws {
        let manager = UnattendedSessionManager()
        let config = NoCloudUbuntuAutoinstall(
            locale: "en_GB.UTF-8",
            timezone: "Europe/London"
        )
        let payload = UnattendedInstallPayload.ubuntuNoCloud(config)
        let bundle = UnattendedInstallBundle(
            id: UUID(),
            payload: payload,
            expirySeconds: 1.0 // 1 second expiry for test
        )
        
        try manager.registerSession(bundle, libraryRoot: tempDirectory)
        
        let sessionDir = tempDirectory.appendingPathComponent("Unattended").appendingPathComponent(bundle.id.uuidString)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sessionDir.appendingPathComponent("meta-data").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sessionDir.appendingPathComponent("user-data").path))
        
        // Wait for expiry
        try await Task.sleep(nanoseconds: 1_500_000_000)
        
        XCTAssertFalse(FileManager.default.fileExists(atPath: sessionDir.path))
    }
}
