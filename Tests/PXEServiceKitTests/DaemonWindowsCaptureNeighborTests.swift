import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Split-lane Windows capture neighbor authority")
struct DaemonWindowsCaptureNeighborTests {
    @Test("a real HTTP peer can be admitted without inventing DHCP observations")
    func resolvesPeerWithoutHostedDNSMasq() async throws {
        let fixture = try await Fixture.make()
        do {
            let before = await fixture.runtime.hasAuthoritativeLazyClientForTesting(address: Fixture.peer)
            #expect(!before)
            let binding = await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer)
            #expect(binding == "020000000037")
            let observed = try await fixture.runtime.telemetrySnapshotForTesting()
            let session = try #require(observed.sessions.value?.first)
            #expect(session.client.ipAddress?.rawValue == Fixture.peer)
            #expect(session.stage == .ipxeMenu)
            #expect(session.deploymentRun == fixture.run)
            // Snapshots intentionally carry session summaries. Read the
            // durable details to verify the observation's actual provenance.
            #expect(session.events.isEmpty)
            let catalog = CatalogStore(catalogURL: fixture.root.appendingPathComponent("Library/catalog.sqlite3"))
            let persisted = try #require(try await catalog.recentClientSessions(limit: 1).first)
            #expect(persisted.id == session.id)
            #expect(persisted.client.macAddress.description == "02:00:00:00:00:37")
            #expect(persisted.client.ipAddress?.rawValue == Fixture.peer)
            #expect(persisted.stage == .ipxeMenu)
            #expect(persisted.deploymentRun == fixture.run)
            #expect(persisted.events.contains { $0.message.contains("kernel neighbor") })
            #expect(!persisted.events.contains { $0.message.contains("DHCP") })
            await fixture.remove()
        } catch { await fixture.remove(); throw error }
    }

    @Test("ordinary catalogues do not acquire capture neighbor authority")
    func normalRunCannotUseNeighborFallback() async throws {
        let fixture = try await Fixture.make(automatic: false)
        let binding = await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer)
        let calls = await fixture.runner.callCount
        #expect(binding == nil)
        #expect(calls == 0)
        await fixture.remove()
    }

    @Test("a changed MAC cannot reuse an already observed peer's capture binding")
    func rejectsMACSwap() async throws {
        let fixture = try await Fixture.make()
        let first = await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer)
        #expect(first == "020000000037")
        await fixture.runner.setOutput(Fixture.row(mac: "02:00:00:00:00:38"))
        let changed = await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer)
        #expect(changed == nil)
        await fixture.remove()
    }

    @Test("overlapping first menu requests share one observed client identity")
    func overlappingRequestsDoNotDuplicateSessions() async throws {
        let fixture = try await Fixture.make()
        let results = Results()
        let lookups = (0..<16).map { _ in
            Task {
                let binding = await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer)
                await results.append(binding)
            }
        }
        do {
            try await waitUntil { await results.count == lookups.count }
            for task in lookups { await task.value }
            let bindings = await results.bindings
            #expect(bindings.count == 16)
            #expect(bindings.allSatisfy { $0 == "020000000037" })
            let observed = try await fixture.runtime.telemetrySnapshotForTesting()
            #expect(observed.sessions.value?.count == 1)
            await fixture.remove()
        } catch {
            await fixture.runtime.invalidateAutomaticWindowsNeighborForTesting()
            await fixture.runner.release()
            for task in lookups { task.cancel() }
            for task in lookups { await task.value }
            await fixture.remove()
            throw error
        }
    }

    @Test("old-run, owner, Stop and interface changes reject an in-flight lookup", arguments: Change.allCases)
    func rejectsAuthorityChanges(_ change: Change) async throws {
        let fixture = try await Fixture.make(suspended: true)
        let lookup = Task {
            await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer)
        }
        do {
            try await waitUntil { await fixture.runner.isWaiting }
            switch change {
            case .run:
                await fixture.runtime.setActiveDeploymentRunIdentityForTesting(.init(
                    serviceInstanceID: UUID(), publicationGenerationID: UUID(), catalogRevision: 1
                ))
            case .owner:
                await fixture.runtime.replaceAutomaticWindowsNeighborOwnerForTesting()
            case .stop:
                await fixture.runtime.invalidateAutomaticWindowsNeighborForTesting()
            case .interface:
                fixture.interfaces.setAvailable(false)
            }
            await fixture.runner.release()
            let result = await lookup.value
            #expect(result == nil)
            await fixture.remove()
        } catch {
            await fixture.runner.release()
            lookup.cancel()
            _ = await lookup.value
            await fixture.remove()
            throw error
        }
    }

    @Test("off-subnet and missing peers never establish a current session")
    func rejectsMissingOrRoutedPeer() async throws {
        let fixture = try await Fixture.make()
        do {
            let routed = await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: "198.51.100.37")
            #expect(routed == nil)
            await fixture.runner.setOutput("")
            let missing = await fixture.runtime.resolvedCurrentLazyClientBindingForTesting(address: Fixture.peer)
            #expect(missing == nil)
            let observed = try await fixture.runtime.telemetrySnapshotForTesting()
            #expect(observed.sessions.value?.isEmpty == true)
            await fixture.remove()
        } catch { await fixture.remove(); throw error }
    }

    enum Change: CaseIterable, Sendable { case run, owner, stop, interface }

    private func waitUntil(condition: @Sendable () async -> Bool) async throws {
        let deadline = ContinuousClock().now.advanced(by: .seconds(2))
        while !(await condition()) {
            guard ContinuousClock().now < deadline else { throw Timeout() }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private struct Timeout: Error {}

    private actor Results {
        private(set) var bindings: [String?] = []
        var count: Int { bindings.count }
        func append(_ value: String?) { bindings.append(value) }
    }

    private struct Fixture: Sendable {
        static let peer = "192.0.2.37"
        let root: URL
        let runtime: DaemonServiceRuntime
        let runner: NeighborRunner
        let interfaces: Interfaces
        let run: DeploymentRunIdentity

        static func row(mac: String = "02:00:00:00:00:37") -> String {
            "? (\(peer)) at \(mac) on en7 ifscope [ethernet]\n"
        }

        static func make(automatic: Bool = true, suspended: Bool = false) async throws -> Fixture {
            let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
                .appendingPathComponent("IPXeaseNeighborScope-\(UUID().uuidString)", isDirectory: true)
            let tftp = root.appendingPathComponent("TFTP", isDirectory: true)
            let library = root.appendingPathComponent("Library", isDirectory: true)
            try FileManager.default.createDirectory(at: tftp, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
            do {
                let id = UUID()
                let qualification = WindowsMediaQualification(
                    isoSHA256: String(repeating: "a", count: 64), isoByteCount: 1_024,
                    displayName: "Neighbor metadata fixture",
                    metadata: WindowsMediaMetadata(
                        qualificationID: "neighbor-metadata-fixture", build: 26_100,
                        servicingBuild: 1, language: "en-US", bootIndex: 2,
                        editions: ["Neighbor metadata fixture"]
                    ), requiredFiles: []
                )
                let image = ManagedBootImage(
                    id: id, originalFilename: "neighbor-fixture.iso", storedFilename: "\(id.uuidString).iso",
                    byteCount: 1_024, sha256: qualification.isoSHA256, importedAt: Date(),
                    classification: qualification.classification(), state: .ready
                )
                let profile = BootProfile(name: "Exact neighbor capture", imageID: id, allowedFirmware: [.uefiX64])
                let catalog = ImageCatalog(revision: 1, images: [image])
                let scope = try #require(try DaemonAutomaticWindowsCaptureScope(
                    capture: DaemonQualificationCapturePayload(
                        imageID: id, firmware: .uefiX64, profileID: profile.id,
                        windowsSMBMode: .authenticatedSession
                    ), sourceMode: .authenticatedSession, catalog: catalog, profiles: [profile]
                ))
                try await CatalogStore(catalogURL: library.appendingPathComponent("catalog.sqlite3")).save(catalog)
                let interfaces = Interfaces()
                let resolver = IPv4InterfaceResolver(candidates: { interfaces.candidates() })
                let binding = try resolver.resolve(interfaceName: "en7", address: "192.0.2.80")
                let runner = NeighborRunner(output: row(), suspended: suspended)
                let runtime = DaemonServiceRuntime(baseRoot: root, interfaceResolver: resolver)
                _ = try await runtime.beginDataPlaneObservationCaptureForTesting(tftpRoot: tftp)
                let run = DeploymentRunIdentity(
                    serviceInstanceID: UUID(), publicationGenerationID: UUID(), catalogRevision: 1
                )
                try await runtime.configureAutomaticWindowsNeighborForTesting(
                    scope: automatic ? scope : nil, binding: binding, deploymentRun: run, runner: runner
                )
                return Fixture(root: root, runtime: runtime, runner: runner, interfaces: interfaces, run: run)
            } catch { try? FileManager.default.removeItem(at: root); throw error }
        }

        func remove() async {
            await runner.release()
            await runtime.finishDataPlaneObservationCaptureForTesting()
            try? FileManager.default.removeItem(at: root)
        }
    }

    private actor NeighborRunner: CommandRunning {
        var output: String
        var suspended: Bool
        private var continuation: CheckedContinuation<Void, Never>?
        private(set) var callCount = 0
        var isWaiting: Bool { continuation != nil }

        init(output: String, suspended: Bool) { self.output = output; self.suspended = suspended }
        func setOutput(_ value: String) { output = value }
        func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
            callCount += 1
            if suspended { await withCheckedContinuation { continuation = $0 } }
            return CommandResult(status: 0, standardOutput: Data(output.utf8), standardError: Data())
        }
        func release() {
            suspended = false
            let pending = continuation
            continuation = nil
            pending?.resume()
        }
    }

    private final class Interfaces: @unchecked Sendable {
        private let lock = NSLock()
        private var available = true
        func setAvailable(_ value: Bool) { lock.withLock { available = value } }
        func candidates() -> [IPv4InterfaceCandidate] {
            lock.withLock {
                available ? [IPv4InterfaceCandidate(
                    name: "en7", address: "192.0.2.80", netmask: "255.255.255.0",
                    isUp: true, isRunning: true, isLoopback: false, linkKind: .ethernet
                )] : []
            }
        }
    }
}
