import Foundation
import PXECore

/// A bounded result from checking the bundled model payload. Runtime
/// composition may supply a stronger compatibility probe, while the default
/// checks the sealed bundle manifest and model identity.
public struct GemmaAssistanceModelProbeResult: Equatable, Sendable {
    public var availability: GemmaModelAvailability
    public var modelIdentity: String?
    public var detail: String?

    public init(
        availability: GemmaModelAvailability,
        modelIdentity: String? = nil,
        detail: String? = nil
    ) {
        self.availability = availability
        self.modelIdentity = modelIdentity
        self.detail = detail
    }

    public static func available(modelIdentity: String) -> Self {
        Self(availability: .available, modelIdentity: modelIdentity)
    }

    public static func unavailable(
        detail: String = "The bundled local model is not installed."
    ) -> Self {
        Self(availability: .unavailable, detail: detail)
    }

    public static func incompatible(
        detail: String = "The bundled local model failed its integrity or compatibility checks."
    ) -> Self {
        Self(availability: .incompatible, detail: detail)
    }

    public static func unknown(
        detail: String = "The local model status has not been confirmed."
    ) -> Self {
        Self(availability: .unknown, detail: detail)
    }
}

/// Controller-confirmed execution truth for one advisory entry point. The
/// invoked cases are derived only from the classifier's exact physical-boundary
/// outcome; controller admission and capacity refusals remain pre-invocation.
enum GemmaAdvisoryControllerExecution<Output: Equatable & Sendable>: Equatable, Sendable {
    case notAdmitted
    case notInvoked
    case capacityBeforeInvocation
    case invokedAbstained
    case invokedResultInvalidated
    case invokedFailure
    case invokedSuccess(Output)

    var modelWasInvoked: Bool {
        switch self {
        case .notAdmitted, .notInvoked, .capacityBeforeInvocation:
            false
        case .invokedAbstained, .invokedResultInvalidated, .invokedFailure, .invokedSuccess:
            true
        }
    }
}

/// Stronger module-internal boundary used where audit authority must derive
/// from controller-confirmed execution rather than caller-side prediction.
protocol GemmaAdvisoryExecutionControlling: GemmaEvidenceClassifying {
    /// Operator-use preparation. Passive status never calls this boundary.
    func prepareAdvisoryExecutionBinding() async throws -> GemmaAdvisoryExecutionBinding?

    func classify(
        _ bundle: ISOEvidenceBundle,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding
    ) async -> GemmaAdvisoryControllerExecution<GemmaEvidenceVerdict>

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding
    ) async -> GemmaAdvisoryControllerExecution<GemmaFailureVerdict>
}

extension GemmaAdvisoryExecutionControlling {
    func prepareAdvisoryExecutionBinding() async throws -> GemmaAdvisoryExecutionBinding? {
        try Task.checkCancellation()
        let binding = advisoryExecutionBinding
        return binding.permitsModelInvocation ? binding : nil
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding
    ) async -> GemmaAdvisoryControllerExecution<GemmaFailureVerdict> {
        .notAdmitted
    }
}

/// A bounded dynamic gate with generic evidence and failure-advice entry
/// points. Pass 09 runtime composition uses it only for ISO/source evidence.
/// It starts disabled, so model work cannot begin before the service applies
/// the persisted requested preference through the typed policy contract.
public actor GemmaAssistanceController: GemmaAdvisoryExecutionControlling {
    public typealias ModelProbe = @Sendable () async -> GemmaAssistanceModelProbeResult

    private let classifier: any GemmaEvidenceClassifying
    private let modelProbe: ModelProbe
    private nonisolated let state: GemmaAssistanceAtomicState
    private var activeInferenceCancellation: (@Sendable () -> Void)?

    private enum LegacyInvocationCompletion<Output: Equatable & Sendable>: Sendable {
        case notAdmitted
        case capacityBeforeInvocation
        case invokedAbstained
        case invokedResultInvalidated
        case invokedSuccess(Output)

    }

    public init(
        classifier: any GemmaEvidenceClassifying,
        locator: GemmaModelLocator = GemmaModelLocator()
    ) {
        self.classifier = classifier
        modelProbe = {
            Self.probePayload(using: locator)
        }
        state = GemmaAssistanceAtomicState(status: Self.unconfirmedStatus)
    }

    public init(
        classifier: any GemmaEvidenceClassifying,
        modelProbe: @escaping ModelProbe
    ) {
        self.classifier = classifier
        self.modelProbe = modelProbe
        state = GemmaAssistanceAtomicState(status: Self.unconfirmedStatus)
    }

    /// Observes the current policy and last confirmed availability without
    /// inspecting the payload, changing its revision, or opening model admission.
    /// An unknown availability remains explicitly unverified.
    public func policyStatus() throws -> GemmaAssistanceStatus {
        try Task.checkCancellation()
        let current = state.snapshot()
        try current.validate()
        return current
    }

    /// Restores saved permission without preparing the payload. An enabled
    /// but unverified preference never carries an identity or permits inference.
    @discardableResult
    public func restoreRequestedPolicy(
        _ request: GemmaAssistancePolicyRequest
    ) throws -> GemmaAssistanceStatus {
        try request.validate()
        try Task.checkCancellation()
        let current = state.snapshot()
        guard request.expectedRevision == current.revision else {
            throw GemmaAssistanceContractError.revisionMismatch(
                expected: request.expectedRevision, actual: current.revision
            )
        }
        guard current.policy != request.policy else { return current }
        var candidate = current
        candidate.policy = request.policy
        if request.policy == .enabled {
            candidate.availability = .unknown
            candidate.modelIdentity = nil
            candidate.detail = "Model availability has not been checked for this permission."
        }
        try candidate.validate()
        if current.revision == UInt64(Int64.max) {
            candidate.policy = .disabled
            state.replace(with: candidate)
            cancelActiveInference()
            throw GemmaAssistanceContractError.revisionExhausted
        }
        let updated = try Self.revised(candidate, after: current.revision)
        state.replace(with: updated)
        cancelActiveInference()
        return updated
    }

    /// Produces one verified, revision-bound admission for an explicit use.
    /// Reentrant disable, re-enable, or status changes invalidate the original
    /// request; a completed probe must never reopen a changed permission.
    func prepareAdvisoryExecutionBinding() async throws -> GemmaAdvisoryExecutionBinding? {
        try Task.checkCancellation()
        let admitted = state.snapshot()
        try admitted.validate()
        guard admitted.policy == .enabled else { return nil }
        if admitted.permitsModelInvocation {
            return Self.executionBinding(for: admitted)
        }
        let probe = await modelProbe()
        try Task.checkCancellation()
        let latest = state.snapshot()
        guard latest.revision == admitted.revision,
              latest.policy == .enabled else { return nil }
        let candidate = Self.makeStatus(
            policy: latest.policy, probe: probe, revision: latest.revision
        )
        try candidate.validate()
        guard candidate != latest else { return nil }
        if latest.revision == UInt64(Int64.max) {
            var closed = candidate
            closed.policy = .disabled
            state.replace(with: closed)
            cancelActiveInference()
            throw GemmaAssistanceContractError.revisionExhausted
        }
        let updated = try Self.revised(candidate, after: latest.revision)
        state.replace(with: updated)
        cancelActiveInference()
        return updated.permitsModelInvocation ? Self.executionBinding(for: updated) : nil
    }

    /// Rechecks payload state without changing the service-owned policy.
    @discardableResult
    public func status() async throws -> GemmaAssistanceStatus {
        let probe = await modelProbe()
        try Task.checkCancellation()
        let current = state.snapshot()
        let candidate = Self.makeStatus(
            policy: current.policy,
            probe: probe,
            revision: current.revision
        )
        try candidate.validate()
        guard candidate != current else { return current }
        if current.revision == UInt64(Int64.max) {
            var closed = candidate
            closed.policy = .disabled
            state.replace(with: closed)
            cancelActiveInference()
            throw GemmaAssistanceContractError.revisionExhausted
        }
        let updated = try Self.revised(candidate, after: current.revision)
        try updated.validate()
        state.replace(with: updated)
        cancelActiveInference()
        return updated
    }

    /// Applies one optimistic policy mutation and returns the authoritative
    /// post-mutation status. Disabling closes the gate before any suspension;
    /// enabling waits for a compatibility probe and revalidates the revision.
    @discardableResult
    public func setPolicy(
        _ request: GemmaAssistancePolicyRequest
    ) async throws -> GemmaAssistanceStatus {
        try request.validate()
        try Task.checkCancellation()
        let current = state.snapshot()
        guard request.expectedRevision == current.revision else {
            throw GemmaAssistanceContractError.revisionMismatch(
                expected: request.expectedRevision,
                actual: current.revision
            )
        }

        if request.policy == .disabled {
            var candidate = current
            candidate.policy = .disabled
            if current.revision == UInt64(Int64.max) {
                state.replace(with: candidate)
                cancelActiveInference()
                throw GemmaAssistanceContractError.revisionExhausted
            }
            let updated = try Self.revised(candidate, after: current.revision)
            try updated.validate()
            state.replace(with: updated)
            cancelActiveInference()
            return updated
        }

        let probe = await modelProbe()
        try Task.checkCancellation()
        let latest = state.snapshot()
        guard request.expectedRevision == latest.revision else {
            throw GemmaAssistanceContractError.revisionMismatch(
                expected: request.expectedRevision,
                actual: latest.revision
            )
        }
        if latest.revision == UInt64(Int64.max) {
            var closed = latest
            closed.policy = .disabled
            state.replace(with: closed)
            cancelActiveInference()
            throw GemmaAssistanceContractError.revisionExhausted
        }
        let candidate = Self.makeStatus(
            policy: request.policy,
            probe: probe,
            revision: latest.revision
        )
        let updated = try Self.revised(candidate, after: latest.revision)
        try updated.validate()
        state.replace(with: updated)
        cancelActiveInference()
        return updated
    }

    public func classify(_ bundle: ISOEvidenceBundle) async throws -> GemmaEvidenceVerdict? {
        guard let binding = try await prepareAdvisoryExecutionBinding() else { return nil }
        let entryMarker = GemmaLegacyInvocationEntryMarker()
        switch try await executeLegacyClassification(
            bundle,
            boundTo: binding,
            entryMarker: entryMarker
        ) {
        case .notAdmitted, .invokedAbstained, .invokedResultInvalidated:
            return nil
        case .capacityBeforeInvocation:
            throw GemmaClassificationError.inferenceCapacityUnavailable
        case .invokedSuccess(let verdict):
            return verdict
        }
    }

    func classify(
        _ bundle: ISOEvidenceBundle,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding
    ) async -> GemmaAdvisoryControllerExecution<GemmaEvidenceVerdict> {
        guard !Task.isCancelled else { return .notInvoked }
        guard bindingIsCurrentAndPermitted(executionBinding) else {
            return .notAdmitted
        }
        guard let classifier = classifier as? any GemmaPhysicalExecutionClassifying else {
            return .notInvoked
        }
        guard activeInferenceCancellation == nil else {
            return .capacityBeforeInvocation
        }
        let task = Task {
            await classifier.classifyWithPhysicalExecution(bundle)
        }
        activeInferenceCancellation = { task.cancel() }
        defer { activeInferenceCancellation = nil }
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        return controllerExecution(for: outcome, boundTo: executionBinding)
    }

    public func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?
    ) async throws -> GemmaFailureVerdict? {
        let entryMarker = GemmaLegacyInvocationEntryMarker()
        switch try await executeLegacyFailureInterpretation(
            stageReached: stageReached,
            errorDescriptions: errorDescriptions,
            kernelOutputExcerpt: kernelOutputExcerpt,
            initrdOutputExcerpt: initrdOutputExcerpt,
            profileDisplayName: profileDisplayName,
            boundTo: advisoryExecutionBinding,
            entryMarker: entryMarker
        ) {
        case .notAdmitted, .invokedAbstained, .invokedResultInvalidated:
            return nil
        case .capacityBeforeInvocation:
            throw GemmaClassificationError.inferenceCapacityUnavailable
        case .invokedSuccess(let verdict):
            return verdict
        }
    }

    func interpretSessionFailure(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding
    ) async -> GemmaAdvisoryControllerExecution<GemmaFailureVerdict> {
        guard !Task.isCancelled else { return .notInvoked }
        guard bindingIsCurrentAndPermitted(executionBinding) else {
            return .notAdmitted
        }
        guard let classifier = classifier as? any GemmaPhysicalExecutionClassifying else {
            return .notInvoked
        }
        guard activeInferenceCancellation == nil else {
            return .capacityBeforeInvocation
        }
        let task = Task {
            await classifier.interpretSessionFailureWithPhysicalExecution(
                stageReached: stageReached,
                errorDescriptions: errorDescriptions,
                kernelOutputExcerpt: kernelOutputExcerpt,
                initrdOutputExcerpt: initrdOutputExcerpt,
                profileDisplayName: profileDisplayName
            )
        }
        activeInferenceCancellation = { task.cancel() }
        defer { activeInferenceCancellation = nil }
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        return controllerExecution(for: outcome, boundTo: executionBinding)
    }

    /// Disabled and non-available states hide the identity as well as the
    /// invocation methods. This prevents ManagedLibrary from applying a
    /// previously cached Gemma verdict while assistance is off.
    public nonisolated var modelIdentity: String? {
        let status = state.snapshot()
        return status.permitsModelInvocation ? status.modelIdentity : nil
    }

    public nonisolated var advisoryExecutionBinding: GemmaAdvisoryExecutionBinding {
        Self.executionBinding(for: state.snapshot())
    }

    private nonisolated static func executionBinding(
        for status: GemmaAssistanceStatus
    ) -> GemmaAdvisoryExecutionBinding {
        GemmaAdvisoryExecutionBinding(
            permitsModelInvocation: status.permitsModelInvocation,
            assistanceStatusRevision: status.revision,
            modelIdentitySHA256: status.permitsModelInvocation ? status.modelIdentity : nil
        )
    }

    private static let unconfirmedStatus = GemmaAssistanceStatus(
        policy: .disabled,
        availability: .unknown,
        detail: "The local model status has not been confirmed.",
        revision: 1
    )

    private static func makeStatus(
        policy: GemmaAssistancePolicy,
        probe: GemmaAssistanceModelProbeResult,
        revision: UInt64
    ) -> GemmaAssistanceStatus {
        GemmaAssistanceStatus(
            policy: policy,
            availability: probe.availability,
            modelIdentity: probe.modelIdentity,
            detail: probe.detail,
            revision: revision
        )
    }

    private static func revised(
        _ status: GemmaAssistanceStatus,
        after currentRevision: UInt64
    ) throws -> GemmaAssistanceStatus {
        guard currentRevision < UInt64(Int64.max) else {
            throw GemmaAssistanceContractError.revisionExhausted
        }
        var revised = status
        revised.revision = currentRevision + 1
        return revised
    }

    private static func probePayload(using locator: GemmaModelLocator) -> GemmaAssistanceModelProbeResult {
        do {
            guard try locator.locate() != nil else {
                return .unavailable()
            }
            return .unknown(
                detail: "The Gemma payload is installed, but runtime compatibility has not been confirmed."
            )
        } catch {
            return .incompatible()
        }
    }

    private func executeLegacyClassification(
        _ bundle: ISOEvidenceBundle,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding,
        entryMarker: GemmaLegacyInvocationEntryMarker
    ) async throws -> LegacyInvocationCompletion<GemmaEvidenceVerdict> {
        guard bindingIsCurrentAndPermitted(executionBinding) else {
            return .notAdmitted
        }
        guard activeInferenceCancellation == nil else {
            return .capacityBeforeInvocation
        }
        let classifier = self.classifier
        let task = Task {
            try Task.checkCancellation()
            entryMarker.markEntered()
            return try await classifier.classify(bundle)
        }
        activeInferenceCancellation = { task.cancel() }
        defer { activeInferenceCancellation = nil }
        do {
            let verdict = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            guard bindingIsCurrentAndPermitted(executionBinding) else {
                return .invokedResultInvalidated
            }
            guard let verdict else { return .invokedAbstained }
            return .invokedSuccess(verdict)
        } catch {
            if let classificationError = error as? GemmaClassificationError,
               classificationError == .inferenceCapacityUnavailable {
                throw error
            }
            guard entryMarker.wasEntered else { throw error }
            guard bindingIsCurrentAndPermitted(executionBinding) else {
                return .invokedResultInvalidated
            }
            throw error
        }
    }

    private func executeLegacyFailureInterpretation(
        stageReached: String?,
        errorDescriptions: [String],
        kernelOutputExcerpt: String?,
        initrdOutputExcerpt: String?,
        profileDisplayName: String?,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding,
        entryMarker: GemmaLegacyInvocationEntryMarker
    ) async throws -> LegacyInvocationCompletion<GemmaFailureVerdict> {
        guard bindingIsCurrentAndPermitted(executionBinding) else {
            return .notAdmitted
        }
        guard activeInferenceCancellation == nil else {
            return .capacityBeforeInvocation
        }
        let classifier = self.classifier
        let task = Task {
            try Task.checkCancellation()
            entryMarker.markEntered()
            return try await classifier.interpretSessionFailure(
                stageReached: stageReached,
                errorDescriptions: errorDescriptions,
                kernelOutputExcerpt: kernelOutputExcerpt,
                initrdOutputExcerpt: initrdOutputExcerpt,
                profileDisplayName: profileDisplayName
            )
        }
        activeInferenceCancellation = { task.cancel() }
        defer { activeInferenceCancellation = nil }
        do {
            let verdict = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            guard bindingIsCurrentAndPermitted(executionBinding) else {
                return .invokedResultInvalidated
            }
            guard let verdict else { return .invokedAbstained }
            return .invokedSuccess(verdict)
        } catch {
            if let classificationError = error as? GemmaClassificationError,
               classificationError == .inferenceCapacityUnavailable {
                throw error
            }
            guard entryMarker.wasEntered else { throw error }
            guard bindingIsCurrentAndPermitted(executionBinding) else {
                return .invokedResultInvalidated
            }
            throw error
        }
    }

    private nonisolated func bindingIsCurrentAndPermitted(
        _ executionBinding: GemmaAdvisoryExecutionBinding
    ) -> Bool {
        executionBinding.permitsModelInvocation
            && advisoryExecutionBinding == executionBinding
    }

    private nonisolated func controllerExecution<Output: Equatable & Sendable>(
        for outcome: GemmaPhysicalExecutionOutcome<Output>,
        boundTo executionBinding: GemmaAdvisoryExecutionBinding
    ) -> GemmaAdvisoryControllerExecution<Output> {
        switch outcome {
        case .notInvoked(let reason, _):
            return reason == .capacityUnavailable
                ? .capacityBeforeInvocation
                : .notInvoked
        case .invokedAbstained:
            return bindingIsCurrentAndPermitted(executionBinding)
                ? .invokedAbstained
                : .invokedResultInvalidated
        case .invokedSuccess(let output):
            return bindingIsCurrentAndPermitted(executionBinding)
                ? .invokedSuccess(output)
                : .invokedResultInvalidated
        case .invokedFailure, .invokedCancelled, .invokedTimedOut:
            return bindingIsCurrentAndPermitted(executionBinding)
                ? .invokedFailure
                : .invokedResultInvalidated
        }
    }

    private func cancelActiveInference() {
        activeInferenceCancellation?()
    }
}

/// Compatibility-only entry tracking for the legacy public throwing methods.
/// Audited execution never consults this marker; it consumes the classifier's
/// exact `GemmaPhysicalExecutionOutcome` instead.
private final class GemmaLegacyInvocationEntryMarker: @unchecked Sendable {
    private let lock = NSLock()
    private var entered = false

    var wasEntered: Bool { lock.withLock { entered } }

    func markEntered() {
        lock.withLock { entered = true }
    }
}

/// GemmaEvidenceClassifying exposes a synchronous modelIdentity alongside
/// async methods. This tiny lock-backed snapshot keeps those observations
/// coherent with actor policy updates. Every mutable field is lock guarded.
private final class GemmaAssistanceAtomicState: @unchecked Sendable {
    private let lock = NSLock()
    private var status: GemmaAssistanceStatus

    init(status: GemmaAssistanceStatus) {
        self.status = status
    }

    func snapshot() -> GemmaAssistanceStatus {
        lock.withLock { status }
    }

    func replace(with status: GemmaAssistanceStatus) {
        lock.withLock { self.status = status }
    }
}
