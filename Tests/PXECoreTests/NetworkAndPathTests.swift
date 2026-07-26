import Foundation
import Testing
@testable import PXECore

@Suite("Validated network values")
struct NetworkValueTests {
    @Test("IPv4 values are canonical and subnet arithmetic is correct")
    func ipv4AndSubnet() throws {
        let address = try IPv4Address("192.168.50.42")
        let subnet = try IPv4Subnet(cidr: "192.168.50.0/24")

        #expect(address.rawValue == "192.168.50.42")
        #expect(subnet.contains(address))
        #expect(subnet.netmask.rawValue == "255.255.255.0")
        #expect(subnet.broadcastAddress.rawValue == "192.168.50.255")
        #expect(!subnet.contains(try IPv4Address("192.168.51.1")))
    }

    @Test("Ambiguous or malformed addresses are rejected")
    func invalidIPv4() {
        for value in ["192.168.001.1", "256.1.1.1", "1.2.3", "1.2.3.-1"] {
            do {
                _ = try IPv4Address(value)
                Issue.record("Expected \(value) to be rejected")
            } catch {
                #expect(error is NetworkValueError)
            }
        }
    }

    @Test("MAC addresses normalize and validate during decoding")
    func macAddress() throws {
        let address = try MACAddress("aa-bb-cc-01-02-ff")
        #expect(address.rawValue == "AA:BB:CC:01:02:FF")

        let encoded = try JSONEncoder().encode(address)
        #expect(try JSONDecoder().decode(MACAddress.self, from: encoded) == address)

        let invalid = Data(#""not-a-mac""#.utf8)
        do {
            _ = try JSONDecoder().decode(MACAddress.self, from: invalid)
            Issue.record("Invalid encoded MAC address should fail")
        } catch {
            #expect(error is NetworkValueError)
        }
    }
}

@Suite("Managed content paths")
struct ManagedContentPathTests {
    @Test("HTTP paths decode once and remain relative")
    func normalizeHTTPPath() throws {
        let path = try HTTPRequestPathNormalizer.normalize(
            "/assets/image%20one/casper/vmlinuz?cache=1",
            removingPrefix: "/assets"
        )
        #expect(path.rawValue == "image one/casper/vmlinuz")
    }

    @Test("Traversal, hidden metadata, and alternate separators are rejected")
    func rejectsUnsafePaths() {
        let values = [
            "../secret",
            "image/../../secret",
            ".DS_Store",
            "__MACOSX/resource",
            "image\\secret",
            "/etc/passwd",
            "image//kernel",
        ]
        for value in values {
            do {
                _ = try ManagedRelativePath(rawValue: value)
                Issue.record("Expected \(value) to be rejected")
            } catch {
                #expect(error is ContentPathError)
            }
        }

        do {
            _ = try HTTPRequestPathNormalizer.normalize(
                "/assets/image/%2e%2e/secret",
                removingPrefix: "/assets"
            )
            Issue.record("Encoded traversal should be rejected")
        } catch {
            #expect(error is ContentPathError)
        }
    }

    @Test("Symlinks cannot escape a managed content root")
    func symlinkEscape() throws {
        let fileManager = FileManager.default
        let temporary = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let rootURL = temporary.appendingPathComponent("root", isDirectory: true)
        let outsideURL = temporary.appendingPathComponent("outside", isDirectory: true)
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: outsideURL, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: temporary) }

        let linkURL = rootURL.appendingPathComponent("escape")
        try fileManager.createSymbolicLink(at: linkURL, withDestinationURL: outsideURL)

        let root = try ManagedContentRoot(url: rootURL)
        let path = try ManagedRelativePath("escape/secret.iso")
        do {
            _ = try root.resolve(path, mustExist: false)
            Issue.record("Escaping symlink should be rejected")
        } catch let error as ContentPathError {
            if case .outsideRoot = error {
                // Expected: containment is checked as soon as the symlink is resolved.
            } else {
                Issue.record("Unexpected path error: \(error)")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
