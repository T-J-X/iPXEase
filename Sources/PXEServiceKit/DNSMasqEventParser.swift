import Foundation
import PXECore

public enum DNSMasqParsedEvent: Sendable {
    case macEvent(mac: String, ip: String?, event: PXECore.ClientSessionEvent)
    case ipEvent(ip: String, event: PXECore.ClientSessionEvent)
}

public struct DNSMasqEventParser: Sendable {
    public init() {}
    
    public func parse(line: String) -> DNSMasqParsedEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("DHCPDISCOVER") {
            if let mac = extractMAC(trimmed) {
                return .macEvent(mac: mac, ip: nil, event: PXECore.ClientSessionEvent(sequence: 0, stage: .discovered, message: "DHCP Discover received"))
            }
        } else if trimmed.contains("DHCPOFFER") {
            if let mac = extractMAC(trimmed), let ip = extractDHCPIP(trimmed) {
                return .macEvent(mac: mac, ip: ip, event: PXECore.ClientSessionEvent(sequence: 0, stage: .ipxeMenu, message: "DHCP Offer sent for \(ip)"))
            }
        } else if trimmed.contains("DHCPREQUEST") {
            if let mac = extractMAC(trimmed), let ip = extractDHCPIP(trimmed) {
                return .macEvent(mac: mac, ip: ip, event: PXECore.ClientSessionEvent(sequence: 0, stage: .ipxeMenu, message: "DHCP Request received for \(ip)"))
            }
        } else if trimmed.contains("DHCPACK") {
            if let mac = extractMAC(trimmed), let ip = extractDHCPIP(trimmed) {
                return .macEvent(mac: mac, ip: ip, event: PXECore.ClientSessionEvent(sequence: 0, stage: .ipxeMenu, message: "DHCP Ack sent for \(ip)"))
            }
        } else if trimmed.contains("sent ") && trimmed.contains(" to ") {
            if let ip = extractTFTPTargetIP(from: trimmed), let file = extractFile(from: trimmed) {
                return .ipEvent(ip: ip, event: PXECore.ClientSessionEvent(sequence: 0, stage: .transferringAssets, message: "TFTP sent \(file)"))
            }
        }
        return nil
    }
    
    private func extractMAC(_ line: String) -> String? {
        let pattern = /([0-9a-fA-F]{2}[:-]){5}([0-9a-fA-F]{2})/
        if let match = line.firstMatch(of: pattern) {
            return String(match.0)
        }
        return nil
    }
    
    private func extractDHCPIP(_ line: String) -> String? {
        let pattern = /(?:DHCPOFFER|DHCPREQUEST|DHCPACK)\([^\)]+\)\s+([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3})/
        if let match = line.firstMatch(of: pattern) {
            return String(match.1)
        }
        return nil
    }
    
    private func extractTFTPTargetIP(from line: String) -> String? {
        let pattern = /to\s+([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3})/
        if let match = line.firstMatch(of: pattern) {
            return String(match.1)
        }
        return nil
    }
    
    private func extractFile(from line: String) -> String? {
        let pattern = /sent\s+([^\s]+)\s+to/
        if let match = line.firstMatch(of: pattern) {
            return String(match.1)
        }
        return nil
    }
}
