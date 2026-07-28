import Foundation
import PXECore

public actor SessionTracker {
    private let eventBus: EventBus
    private var sessionsByMAC: [String: PXECore.ClientSession] = [:]
    private var macByIP: [String: String] = [:]
    
    public init(eventBus: EventBus) {
        self.eventBus = eventBus
    }
    
    public func process(mac: String, ip: String?, event: PXECore.ClientSessionEvent) async throws {
        var session = sessionsByMAC[mac]
        if session == nil {
            guard let macAddr = try? PXECore.MACAddress(mac) else { return }
            let ipAddr = ip.flatMap { try? PXECore.IPv4Address($0) }
            let client = PXECore.ClientIdentity(macAddress: macAddr, ipAddress: ipAddr)
            session = PXECore.ClientSession(client: client, startedAt: event.timestamp)
        }
        
        if let ip = ip {
            macByIP[ip] = mac
            if session?.client.ipAddress == nil {
                session?.client.ipAddress = try? PXECore.IPv4Address(ip)
            }
        }
        
        session?.events.append(event)
        session?.stage = event.stage
        session?.endedAt = event.timestamp
        
        if let updatedSession = session {
            sessionsByMAC[mac] = updatedSession
            try await eventBus.publish(clientSession: updatedSession)
            try await eventBus.publish(event: .sessionEvent(event, sessionID: updatedSession.id))
        }
    }
    
    public func process(ip: String, event: PXECore.ClientSessionEvent) async throws {
        guard let mac = macByIP[ip] else { return } // If we don't know the MAC for this IP, drop or stash the event
        try await process(mac: mac, ip: ip, event: event)
    }
}
