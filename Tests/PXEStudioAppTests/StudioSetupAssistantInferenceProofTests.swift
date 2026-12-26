import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

/// Explicit host capability proof only. Ordinary tests never invoke an AI
/// model; the coordinator opts in using synthetic facts without user media.
@MainActor
@Suite("Setup assistant native inference proof", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["PXE_RUN_SETUP_ASSISTANT_PROOF"] == "1"))
struct StudioSetupAssistantInferenceProofTests {
    @Test("native advice identifies useful remedies with host-rendered facts for five bounded setup cases")
    func actualNativeAdviceIsGroundedInOfferedChoices() async throws {
        let generator = StudioSystemSetupAdviceGenerator()
        try #require(generator.availability.isAvailable, "Explicit proof requires the Apple on-device model to be available.")
        let ready = StudioBootImage(
            id: UUID(uuidString: "AC000000-0000-0000-0000-000000000002")!,
            name: "Synthetic Ubuntu fixture", release: "24.04", family: .ubuntu,
            architecture: "x86_64", sizeBytes: 4_096, readiness: .ready, secureBoot: false,
            supportedFirmware: [.uefiX64], checksum: String(repeating: "0", count: 64),
            importedAt: Date(timeIntervalSince1970: 0)
        )
        var bios = ready
        bios.supportedFirmware = [.legacyBIOS]
        var blocked = ready
        blocked.readiness = .actionRequired
        let scenarios: [(String, StudioSetupAssistantContext, String)] = [
            ("manual-profile-review", .init(image: ready, catalogRevision: 1, hasWiredInterface: true, preflightState: .passed), "reviewProfile"),
            ("unsupported-uefi", .init(image: bios, catalogRevision: 1, firmwareTarget: .uefi, hasWiredInterface: true, preflightState: .passed), "reviewFirmware"),
            ("blocked-media", .init(image: blocked, catalogRevision: 1, hasWiredInterface: true, preflightState: .passed), "prepareImage"),
            ("preflight-not-run", .init(image: ready, catalogRevision: 1, hasWiredInterface: true, preflightState: .notRun), "runPreflight"),
            ("preflight-needs-attention", .init(image: ready, catalogRevision: 1, hasWiredInterface: true, preflightState: .needsAttention), "runPreflight"),
        ]
        for (name, context, remedy) in scenarios {
            let session = StudioSetupAssistantSession(context: context, generator: generator)
            session.generateAdvice()
            let deadline = ContinuousClock.now.advanced(by: .seconds(35))
            while session.isGenerating, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
            defer { session.cancel() }
            #expect(!session.isGenerating, "The owned provider request must return; a timeout alone does not release admission.")
            #expect(session.failure == nil)
            let advice = try #require(session.advice)
            #expect(advice.nextOptionIDs.contains(remedy), "The native advice must rank the actual remedy for this case.")
            #expect(try advice.validated(for: session.plan) == advice)
            #expect(advice.explanation.contains(context.preflightState.detail))
            #expect(advice.recommendations.allSatisfy { recommendation in
                session.plan.adviceOptions.contains {
                    $0.id == recommendation.optionID && $0.reasonFactID == recommendation.reasonFactID
                }
            })
            let draft = try? session.plan.makeDisabledDraft()
            #expect(draft?.isEnabled != true)
            #expect(draft?.isDefault != true)
            let evidence: [String: String] = [
                "scenario": name, "explanation": advice.explanation,
                "nextOptionIDs": advice.nextOptionIDs.joined(separator: ","),
                "reasonFactIDs": advice.recommendations.map(\.reasonFactID).joined(separator: ","),
                "preflightState": context.preflightState.rawValue,
                "explanationSource": "validatedHostFacts",
                "model": "Apple SystemLanguageModel.default",
            ]
            let data = try JSONEncoder().encode(evidence)
            print("SETUP_ASSISTANT_PROOF \(String(decoding: data, as: UTF8.self))")
        }
    }
}
