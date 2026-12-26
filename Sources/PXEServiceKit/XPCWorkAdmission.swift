import Foundation

public enum XPCWorkClass: String, Sendable, Equatable {
    /// A separately bounded lane for stop/shutdown work. This lane deliberately
    /// remains available when ordinary and control work have saturated their
    /// global or per-connection quotas.
    case shutdown
    /// Cleanup has its own permit, so client revoke cannot monopolize server Stop.
    case clientCleanup
    case control
    case regular
    case diagnostics
    case importDescriptor
    case mutation
}

public struct XPCWorkLimits: Sendable, Equatable {
    public var globalTotal: Int
    public var globalGeneral: Int
    public var perConnectionTotal: Int
    public var perConnectionGeneral: Int
    public var diagnostics: Int
    public var importDescriptors: Int
    public var mutations: Int
    public var shutdowns: Int
    public var clientCleanups: Int

    public init(
        globalTotal: Int = 32,
        globalGeneral: Int = 24,
        perConnectionTotal: Int = 8,
        perConnectionGeneral: Int = 6,
        diagnostics: Int = 4,
        importDescriptors: Int = 2,
        mutations: Int = 4,
        shutdowns: Int = 1,
        clientCleanups: Int = 1
    ) {
        self.globalTotal = max(globalTotal, 1)
        self.globalGeneral = max(1, min(globalGeneral, self.globalTotal))
        self.perConnectionTotal = max(perConnectionTotal, 1)
        self.perConnectionGeneral = max(1, min(perConnectionGeneral, self.perConnectionTotal))
        self.diagnostics = max(diagnostics, 1)
        self.importDescriptors = max(importDescriptors, 1)
        self.mutations = max(mutations, 1)
        self.shutdowns = max(shutdowns, 1)
        self.clientCleanups = max(clientCleanups, 1)
    }
}

public final class XPCWorkAdmissionController: @unchecked Sendable {
    public let limits: XPCWorkLimits
    public let retryAfterMilliseconds: Int

    private let lock = NSLock()
    private var total = 0
    private var general = 0
    private var totalByConnection: [UUID: Int] = [:]
    private var generalByConnection: [UUID: Int] = [:]
    private var byClass: [XPCWorkClass: Int] = [:]

    public init(limits: XPCWorkLimits = XPCWorkLimits(), retryAfterMilliseconds: Int = 250) {
        self.limits = limits
        self.retryAfterMilliseconds = max(1, min(retryAfterMilliseconds, 60_000))
    }

    public func acquire(connectionID: UUID, workClass: XPCWorkClass) -> XPCWorkPermit? {
        lock.withLock {
            let connectionTotal = totalByConnection[connectionID, default: 0]
            if workClass != .shutdown, workClass != .clientCleanup {
                guard total < limits.globalTotal,
                      connectionTotal < limits.perConnectionTotal else { return nil }
            }

            if workClass != .control, workClass != .shutdown, workClass != .clientCleanup {
                guard general < limits.globalGeneral,
                      generalByConnection[connectionID, default: 0] < limits.perConnectionGeneral else { return nil }
            }
            let classLimit: Int? = switch workClass {
            case .diagnostics: limits.diagnostics
            case .importDescriptor: limits.importDescriptors
            case .mutation: limits.mutations
            case .shutdown: limits.shutdowns
            case .clientCleanup: limits.clientCleanups
            case .control, .regular: nil
            }
            if let classLimit, byClass[workClass, default: 0] >= classLimit { return nil }

            total += 1
            totalByConnection[connectionID, default: 0] += 1
            byClass[workClass, default: 0] += 1
            if workClass != .control, workClass != .shutdown, workClass != .clientCleanup {
                general += 1
                generalByConnection[connectionID, default: 0] += 1
            }
            return XPCWorkPermit(
                controller: self,
                connectionID: connectionID,
                workClass: workClass
            )
        }
    }

    fileprivate func release(connectionID: UUID, workClass: XPCWorkClass) {
        lock.withLock {
            total = max(0, total - 1)
            decrement(&totalByConnection, key: connectionID)
            decrement(&byClass, key: workClass)
            if workClass != .control, workClass != .shutdown, workClass != .clientCleanup {
                general = max(0, general - 1)
                decrement(&generalByConnection, key: connectionID)
            }
        }
    }

    public func snapshot() -> (total: Int, general: Int) {
        lock.withLock { (total, general) }
    }

    private func decrement<Key: Hashable>(_ dictionary: inout [Key: Int], key: Key) {
        let remaining = max(0, dictionary[key, default: 0] - 1)
        if remaining == 0 { dictionary.removeValue(forKey: key) }
        else { dictionary[key] = remaining }
    }
}

public final class XPCWorkPermit: @unchecked Sendable {
    private let lock = NSLock()
    private weak var controller: XPCWorkAdmissionController?
    private let connectionID: UUID
    private let workClass: XPCWorkClass
    private var didRelease = false

    fileprivate init(
        controller: XPCWorkAdmissionController,
        connectionID: UUID,
        workClass: XPCWorkClass
    ) {
        self.controller = controller
        self.connectionID = connectionID
        self.workClass = workClass
    }

    public func release() {
        let controller = lock.withLock { () -> XPCWorkAdmissionController? in
            guard !didRelease else { return nil }
            didRelease = true
            return self.controller
        }
        controller?.release(connectionID: connectionID, workClass: workClass)
    }

    deinit { release() }
}
