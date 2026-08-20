import Foundation
import PXECore

public final class UnattendedSessionManager: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [UUID: UnattendedInstallBundle] = [:]
    
    public init() {}
    
    public func registerSession(_ bundle: UnattendedInstallBundle, libraryRoot: URL) throws {
        lock.lock()
        sessions[bundle.id] = bundle
        lock.unlock()
        
        let sessionDir = libraryRoot.appendingPathComponent("Unattended").appendingPathComponent(bundle.id.uuidString)
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        
        if let metaData = UnattendedPayloadSerializer.serialize(payload: bundle.payload, file: "meta-data") {
            try metaData.write(to: sessionDir.appendingPathComponent("meta-data"))
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: sessionDir.appendingPathComponent("meta-data").path)
        }
        if let userData = UnattendedPayloadSerializer.serialize(payload: bundle.payload, file: "user-data") {
            try userData.write(to: sessionDir.appendingPathComponent("user-data"))
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: sessionDir.appendingPathComponent("user-data").path)
        }
        if let unattendXML = UnattendedPayloadSerializer.serialize(payload: bundle.payload, file: "unattend.xml") {
            try unattendXML.write(to: sessionDir.appendingPathComponent("unattend.xml"))
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: sessionDir.appendingPathComponent("unattend.xml").path)
        }
        
        // Set secure permissions
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sessionDir.path)
        
        Task { [weak self] in
            let nanoseconds = UInt64(bundle.expirySeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            self?.revokeSession(id: bundle.id, libraryRoot: libraryRoot)
        }
    }
    
    public func revokeSession(id: UUID, libraryRoot: URL) {
        lock.lock()
        sessions.removeValue(forKey: id)
        lock.unlock()
        
        let sessionDir = libraryRoot.appendingPathComponent("Unattended").appendingPathComponent(id.uuidString)
        try? FileManager.default.removeItem(at: sessionDir)
    }
    
    public func retrievePayload(id: UUID) -> UnattendedInstallPayload? {
        lock.lock()
        defer { lock.unlock() }
        return sessions[id]?.payload
    }
}
