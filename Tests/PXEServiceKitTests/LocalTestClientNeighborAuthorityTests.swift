import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Owned local Test Boot neighbor authority")
struct LocalTestClientNeighborAuthorityTests {
    @Test("the exact helper-granted client can select a menu without fabricated DHCP")
    func validPeer() async throws {
        let fixture = try await Fixture.make()
        do {
            #expect(await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer) == "020000000037")
            let catalog = CatalogStore(catalogURL: fixture.root.appendingPathComponent("Library/catalog.sqlite3"))
            let session = try #require(try await catalog.recentClientSessions(limit: 1).first)
            #expect(session.stage == .ipxeMenu)
            #expect(session.deploymentRun == fixture.run)
            #expect(session.events.contains { $0.message.contains("helper-granted MAC") })
            #expect(!session.events.contains { $0.message.contains("DHCP") })
            await fixture.remove()
        } catch { await fixture.remove(); throw error }
    }

    @Test("a previous observation cannot mask a changed kernel MAC")
    func swapFailsClosed() async throws {
        let fixture = try await Fixture.make()
        #expect(await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer) == "020000000037")
        await fixture.command.setMAC("02:00:00:00:00:38")
        #expect(await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer) == nil)
        await fixture.remove()
    }

    @Test("revocation ends only this owned client and removes stale menu authority")
    func revokeEndsClient() async throws {
        let fixture = try await Fixture.make()
        #expect(await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer) != nil)
        await fixture.runtime.revokeOwnedLocalTestNeighborForTesting(fixture.sessionID)
        #expect(await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer) == nil)
        let store = CatalogStore(catalogURL: fixture.root.appendingPathComponent("Library/catalog.sqlite3"))
        #expect(try await store.recentClientSessions(limit: 1).first?.endedAt != nil)
        await fixture.remove()
    }

    @Test("off-subnet and server peers cannot acquire this bridge", arguments: ["192.0.2.80", "192.0.2.0", "192.0.2.255", "198.51.100.37"])
    func invalidPeers(_ peer: String) async throws {
        let fixture = try await Fixture.make()
        #expect(await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: peer) == nil)
        #expect(await fixture.command.callCount == 0)
        await fixture.remove()
    }

    private struct Fixture: Sendable {
        static let peer = "192.0.2.37"
        let root: URL
        let runtime: DaemonServiceRuntime
        let command: NeighborCommand
        let run: DeploymentRunIdentity
        let sessionID: UUID
        static func make() async throws -> Self {
            let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("IPXeaseLocalClientFixture-\(UUID().uuidString)")
            let tftp = root.appendingPathComponent("TFTP")
            let library = root.appendingPathComponent("Library")
            try FileManager.default.createDirectory(at: tftp, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
            do {
                // Seed through the real library before binding the run to its committed revision.
                let fixtureLibrary = try ManagedLibrary(root: library, mounter: nil, gemmaClassifier: nil)
                let seededCatalog = try await fixtureLibrary.catalogSnapshot()
                let interfaces = IPv4InterfaceResolver(candidates: {
                    [.init(name: "en7", address: "192.0.2.80", netmask: "255.255.255.0",
                        isUp: true, isRunning: true, isLoopback: false, linkKind: .ethernet)]
                })
                let runtime = DaemonServiceRuntime(baseRoot: root, interfaceResolver: interfaces)
                _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftp)
                let run = DeploymentRunIdentity(serviceInstanceID: UUID(), publicationGenerationID: UUID(), catalogRevision: seededCatalog.revision)
                let command = NeighborCommand()
                let id = try await runtime.configureOwnedLocalTestNeighborForTesting(
                    binding: interfaces.resolve(interfaceName: "en7", address: "192.0.2.80"),
                    deploymentRun: run, runner: command)
                return Self(root: root, runtime: runtime, command: command, run: run, sessionID: id)
            } catch { try? FileManager.default.removeItem(at: root); throw error }
        }
        func remove() async {
            await runtime.finishDataPlaneObservationCaptureForTesting()
            try? FileManager.default.removeItem(at: root)
        }
    }
    private actor NeighborCommand: CommandRunning {
        var mac = "02:00:00:00:00:37"
        private(set) var callCount = 0
        func setMAC(_ value: String) { mac = value }
        func run(executable: URL, arguments: [String], timeout: Duration) -> CommandResult {
            callCount += 1
            return CommandResult(status: 0, standardOutput: Data("? (192.0.2.37) at \(mac) on en7 ifscope [ethernet]\n".utf8), standardError: Data())
        }
    }
}
