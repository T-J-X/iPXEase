import Foundation
import PXECore
import Testing
@testable import PXEServiceKit
@testable import PXEStudioApp

@Suite("Explicit local model payload readiness")
struct InProcessLocalGGUFModelReadinessProbeTests {
    @Test("constructing a readiness adapter does not inspect the payload")
    func constructionIsPassive() async {
        let provider = LocalGGUFReadinessTestProvider()
        _ = InProcessLocalGGUFModelReadinessProbe(payloadProvider: { try await provider.payload() })
        #expect(await provider.calls == 0)
    }

    @Test("every explicit check verifies fresh resources and cannot reuse a successful identity")
    func successDoesNotCacheAuthority() async {
        let provider = LocalGGUFReadinessTestProvider()
        let probe = InProcessLocalGGUFModelReadinessProbe(payloadProvider: { try await provider.payload() })
        let first = await probe.result()
        #expect(first.availability == .available)
        #expect(first.modelIdentity == LocalModelRunnerContract.providerIdentitySHA256)
        await provider.setDisposition(.missing)
        let second = await probe.result()
        #expect(second.availability == .unavailable)
        #expect(second.modelIdentity == nil)
        #expect(await provider.calls == 2)
    }

    @Test("a failed readiness check is retryable after resources are repaired")
    func failureIsNotCached() async {
        let provider = LocalGGUFReadinessTestProvider(disposition: .failure)
        let probe = InProcessLocalGGUFModelReadinessProbe(payloadProvider: { try await provider.payload() })
        let failed = await probe.result()
        #expect(failed.availability == .incompatible)
        await provider.setDisposition(.available)
        let repaired = await probe.result()
        #expect(repaired.availability == .available)
        #expect(repaired.modelIdentity == LocalModelRunnerContract.providerIdentitySHA256)
        #expect(await provider.calls == 2)
    }

    @Test("missing, foreign, failed and cancelled resources never expose admission or private errors",
          arguments: [LocalGGUFReadinessTestProvider.Disposition.missing, .foreign, .failure, .cancelled])
    func rejectedResourcesAreRedacted(_ disposition: LocalGGUFReadinessTestProvider.Disposition) async {
        let provider = LocalGGUFReadinessTestProvider(disposition: disposition)
        let probe = InProcessLocalGGUFModelReadinessProbe(payloadProvider: { try await provider.payload() })
        let result = await probe.result()
        let expected: GemmaModelAvailability = switch disposition {
        case .missing: .unavailable
        case .cancelled: .unknown
        default: .incompatible
        }
        #expect(result.availability == expected)
        #expect(result.modelIdentity == nil)
        #expect(result.detail?.contains("/private/operator-secret") == false)
        #expect(await provider.calls == 1)
    }

    @Test("cancellation after an otherwise verified reply cannot expose readiness")
    func cancellationAfterReplyIsUnknown() async {
        let provider = LocalGGUFReadinessTestProvider()
        let probe = InProcessLocalGGUFModelReadinessProbe(payloadProvider: {
            let payload = try await provider.payload()
            withUnsafeCurrentTask { $0?.cancel() }
            return payload
        })
        let request = Task { await probe.result() }
        let result = await request.value
        #expect(result.availability == .unknown)
        #expect(result.modelIdentity == nil)
        #expect(await provider.calls == 1)
    }
}

actor LocalGGUFReadinessTestProvider {
    enum Disposition: Equatable, Sendable {
        case available, missing, foreign, failure, cancelled
    }

    private var disposition: Disposition
    private(set) var calls = 0

    init(disposition: Disposition = .available) {
        self.disposition = disposition
    }

    func setDisposition(_ disposition: Disposition) {
        self.disposition = disposition
    }

    func payload() throws -> LocalGGUFModelPayload? {
        calls += 1
        switch disposition {
        case .missing: return nil
        case .failure: throw LocalGGUFReadinessFixtureError()
        case .cancelled: throw CancellationError()
        case .available, .foreign:
            return LocalGGUFModelPayload(
                runnerURL: URL(fileURLWithPath: "/unopened-fixture.app/Contents/Library/LaunchServices/PXELocalModelRunner"),
                modelURL: URL(fileURLWithPath: "/unopened-fixture.app/Contents/Resources/ThirdParty/local-model/fixture.gguf"),
                providerIdentitySHA256: disposition == .available
                    ? LocalModelRunnerContract.providerIdentitySHA256
                    : String(repeating: "f", count: 64)
            )
        }
    }
}

private struct LocalGGUFReadinessFixtureError: LocalizedError {
    var errorDescription: String? { "/private/operator-secret must not appear in Settings." }
}
