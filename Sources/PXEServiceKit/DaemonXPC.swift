import Foundation
import PXECore
import Security

public enum DaemonXPCRequestKind: String, Codable, Sendable {
    case snapshot
    case listLibrarySources
    case claimManagementOwner
    case start
    case stop
    case heartbeat
    case importImage
    case preflightImageRemoval
    case removeImage
    case upsertLibrarySource
    case removeLibrarySource
    case commitLibrarySourceScan
    case diagnostics
}

public struct DaemonXPCRequest: Codable, Sendable, Equatable {
    public var protocolVersion: Int
    public var commandID: UUID
    public var kind: DaemonXPCRequestKind
    public var payload: Data

    public init(
        protocolVersion: Int = BackendCapabilities.protocolVersion,
        commandID: UUID = UUID(),
        kind: DaemonXPCRequestKind,
        payload: Data = Data()
    ) {
        self.protocolVersion = protocolVersion
        self.commandID = commandID
        self.kind = kind
        self.payload = payload
    }
}

public struct DaemonXPCResponse: Codable, Sendable, Equatable {
    public var protocolVersion: Int
    public var commandID: UUID
    public var kind: DaemonXPCRequestKind
    public var payload: Data
    public var errorMessage: String?

    public init(
        protocolVersion: Int = BackendCapabilities.protocolVersion,
        commandID: UUID,
        kind: DaemonXPCRequestKind,
        payload: Data = Data(),
        errorMessage: String? = nil
    ) {
        self.protocolVersion = protocolVersion
        self.commandID = commandID
        self.kind = kind
        self.payload = payload
        self.errorMessage = errorMessage
    }

    public func validate(for request: DaemonXPCRequest) throws {
        guard protocolVersion == BackendCapabilities.protocolVersion,
              protocolVersion == request.protocolVersion else {
            throw ServiceError.invalidConfiguration("The helper response protocol version does not match the request.")
        }
        guard commandID == request.commandID else {
            throw ServiceError.invalidConfiguration("The helper response correlation ID does not match the command ID.")
        }
        guard kind == request.kind else {
            throw ServiceError.invalidConfiguration("The helper response kind does not match the request kind.")
        }
    }

    public func decodePayload<Response: CorrelatedServiceResponsePayload>(
        _ type: Response.Type,
        for request: DaemonXPCRequest
    ) throws -> Response {
        try validate(for: request)
        if let errorMessage {
            throw ServiceError.invalidConfiguration(errorMessage)
        }
        let response = try JSONDecoder().decode(type, from: payload)
        guard response.commandID == request.commandID,
              response.commandID == commandID else {
            throw ServiceError.invalidConfiguration("The typed helper response command ID is not correlated with the request.")
        }
        return response
    }
}

@objc(PXEDaemonXPCProtocol)
public protocol PXEDaemonXPCProtocol {
    func negotiateVersion(_ clientVersion: Int, withReply reply: @escaping (Int, NSError?) -> Void)
    func sendRequest(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void)
    func importImage(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    )
}

public struct XPCClientCodeSigningValidator: Sendable {
    public let requirement: String

    public init(requirement: String) {
        self.requirement = requirement
    }

    public static func siblingApplicationRequirement(bundleIdentifier: String = "dev.pxestudio.app") throws -> String {
        try siblingRequirement(bundleIdentifier: bundleIdentifier)
    }

    public static func siblingRequirement(bundleIdentifier: String) throws -> String {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else {
            throw ServiceError.invalidConfiguration("The helper's signing identity is unavailable.")
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            throw ServiceError.invalidConfiguration("The helper's static signing identity is unavailable.")
        }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, [], &information) == errSecSuccess,
              let dictionary = information as? [CFString: Any],
              let teamIdentifier = dictionary[kSecCodeInfoTeamIdentifier] as? String,
              !teamIdentifier.isEmpty else {
            throw ServiceError.invalidConfiguration("The helper is not signed with a team identity.")
        }
        let safeIdentifier = bundleIdentifier.replacingOccurrences(of: "\"", with: "")
        let safeTeam = teamIdentifier.replacingOccurrences(of: "\"", with: "")
        return "identifier \"\(safeIdentifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(safeTeam)\""
    }

    public func validate(_ connection: NSXPCConnection) -> Bool {
        // NSXPCConnection does not expose its audit token in the public macOS SDK. Resolve the
        // connected process immediately by PID, then apply the full designated requirement.
        let attributes = [kSecGuestAttributePid: NSNumber(value: connection.processIdentifier)] as CFDictionary
        var guestCode: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guestCode) == errSecSuccess,
              let guestCode else { return false }
        var requirementObject: SecRequirement?
        guard SecRequirementCreateWithString(requirement as CFString, [], &requirementObject) == errSecSuccess,
              let requirementObject else { return false }
        return SecCodeCheckValidity(guestCode, [], requirementObject) == errSecSuccess
    }
}

public struct DaemonXPCClientIdentity: Sendable, Equatable {
    public let processIdentifier: Int32
    public let effectiveUserIdentifier: UInt32

    public init(processIdentifier: Int32, effectiveUserIdentifier: UInt32) {
        self.processIdentifier = processIdentifier
        self.effectiveUserIdentifier = effectiveUserIdentifier
    }
}

public typealias DaemonXPCRequestHandler = @Sendable (DaemonXPCRequest, DaemonXPCClientIdentity) async -> DaemonXPCResponse
public typealias DaemonXPCImportHandler = @Sendable (DaemonXPCRequest, FileHandle, DaemonXPCClientIdentity) async -> DaemonXPCResponse

public final class PXEDaemonXPCListener: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    public static let defaultMachServiceName = "dev.pxestudio.daemon"
    private let listener: NSXPCListener
    private let validator: XPCClientCodeSigningValidator
    private let handler: DaemonXPCRequestHandler
    private let importHandler: DaemonXPCImportHandler
    private let admissionController: XPCWorkAdmissionController

    public init(
        machServiceName: String = defaultMachServiceName,
        clientRequirement: String,
        admissionController: XPCWorkAdmissionController = XPCWorkAdmissionController(),
        handler: @escaping DaemonXPCRequestHandler,
        importHandler: @escaping DaemonXPCImportHandler
    ) {
        self.listener = NSXPCListener(machServiceName: machServiceName)
        self.validator = XPCClientCodeSigningValidator(requirement: clientRequirement)
        self.handler = handler
        self.importHandler = importHandler
        self.admissionController = admissionController
        super.init()
        listener.setConnectionCodeSigningRequirement(clientRequirement)
        listener.delegate = self
    }

    public func resume() { listener.resume() }
    public func invalidate() { listener.invalidate() }

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard validator.validate(connection) else { return false }
        connection.exportedInterface = NSXPCInterface(with: PXEDaemonXPCProtocol.self)
        let identity = DaemonXPCClientIdentity(
            processIdentifier: connection.processIdentifier,
            effectiveUserIdentifier: connection.effectiveUserIdentifier
        )
        let exportedService = DaemonXPCExportedService(
            identity: identity,
            connectionID: UUID(),
            admissionController: admissionController,
            handler: handler,
            importHandler: importHandler
        )
        connection.exportedObject = exportedService
        connection.interruptionHandler = { [weak exportedService] in exportedService?.invalidate() }
        connection.invalidationHandler = { [weak exportedService] in exportedService?.invalidate() }
        connection.resume()
        return true
    }
}

private final class DaemonXPCExportedService: NSObject, PXEDaemonXPCProtocol, @unchecked Sendable {
    private static let maximumEnvelopeBytes = 2 * 1_024 * 1_024
    private let handler: DaemonXPCRequestHandler
    private let importHandler: DaemonXPCImportHandler
    private let identity: DaemonXPCClientIdentity
    private let connectionID: UUID
    private let admissionController: XPCWorkAdmissionController
    private let taskRegistry = XPCConnectionTaskRegistry()

    init(
        identity: DaemonXPCClientIdentity,
        connectionID: UUID,
        admissionController: XPCWorkAdmissionController,
        handler: @escaping DaemonXPCRequestHandler,
        importHandler: @escaping DaemonXPCImportHandler
    ) {
        self.identity = identity
        self.connectionID = connectionID
        self.admissionController = admissionController
        self.handler = handler
        self.importHandler = importHandler
    }

    func negotiateVersion(_ clientVersion: Int, withReply reply: @escaping (Int, NSError?) -> Void) {
        guard clientVersion >= 1 else {
            reply(0, Self.error("No compatible protocol version is available."))
            return
        }
        reply(min(clientVersion, BackendCapabilities.protocolVersion), nil)
    }

    func sendRequest(_ requestData: Data, withReply reply: @escaping (Data?, NSError?) -> Void) {
        let replyBox = XPCReplyBox(reply)
        do {
            let request = try Self.decodeRequest(requestData)
            guard let permit = admissionController.acquire(
                connectionID: connectionID,
                workClass: request.kind.workClass
            ) else {
                Self.replyBusy(admissionController, replyBox: replyBox)
                return
            }
            launch(permit: permit, replyBox: replyBox) { [self] in
                let response = await self.handler(request, self.identity)
                return response
            }
        } catch {
            replyBox.call(nil, Self.error("The XPC request could not be decoded."))
        }
    }

    func importImage(
        _ requestData: Data,
        readOnlyFileHandle: FileHandle,
        withReply reply: @escaping (Data?, NSError?) -> Void
    ) {
        let replyBox = XPCReplyBox(reply)
        do {
            let request = try Self.decodeRequest(requestData)
            guard request.kind == .importImage else {
                replyBox.call(nil, Self.error("The file-handle request is not an import operation."))
                return
            }
            guard let permit = admissionController.acquire(
                connectionID: connectionID,
                workClass: .importDescriptor
            ) else {
                Self.replyBusy(admissionController, replyBox: replyBox)
                return
            }
            launch(permit: permit, replyBox: replyBox) { [self] in
                let response = await self.importHandler(request, readOnlyFileHandle, self.identity)
                return response
            }
        } catch {
            replyBox.call(nil, Self.error("The XPC import request could not be decoded."))
        }
    }

    func invalidate() {
        taskRegistry.cancelAll()
    }

    private func launch(
        permit: XPCWorkPermit,
        replyBox: XPCReplyBox,
        operation: @escaping @Sendable () async -> DaemonXPCResponse
    ) {
        let taskID = UUID()
        let registry = taskRegistry
        let task = Task {
            await Task.yield()
            defer {
                permit.release()
                registry.complete(taskID)
            }
            guard !Task.isCancelled else {
                replyBox.call(nil, Self.error("The XPC request was cancelled because its connection ended."))
                return
            }
            let response = await operation()
            guard !Task.isCancelled else {
                replyBox.call(nil, Self.error("The XPC request was cancelled because its connection ended."))
                return
            }
            Self.encode(response, replyTo: replyBox)
        }
        taskRegistry.register(task, id: taskID)
    }

    private static func replyBusy(
        _ controller: XPCWorkAdmissionController,
        replyBox: XPCReplyBox
    ) {
        let retry = controller.retryAfterMilliseconds
        replyBox.call(nil, NSError(
            domain: "dev.pxestudio.xpc",
            code: 2,
            userInfo: [
                NSLocalizedDescriptionKey: "PXE Studio is busy; retry after \(retry) ms.",
                NSLocalizedRecoverySuggestionErrorKey: "Retry this operation after \(retry) milliseconds.",
                "retryAfterMilliseconds": retry,
            ]
        ))
    }

    private static func decodeRequest(_ data: Data) throws -> DaemonXPCRequest {
        guard data.count <= maximumEnvelopeBytes else {
            throw ServiceError.invalidConfiguration("The XPC request exceeds the size limit.")
        }
        let request = try JSONDecoder().decode(DaemonXPCRequest.self, from: data)
        guard request.protocolVersion == BackendCapabilities.protocolVersion,
              request.payload.count <= maximumEnvelopeBytes else {
            throw ServiceError.invalidConfiguration("The XPC request version or payload is invalid.")
        }
        return request
    }

    private static func encode(_ response: DaemonXPCResponse, replyTo replyBox: XPCReplyBox) {
        do {
            let encoded = try JSONEncoder().encode(response)
            guard encoded.count <= maximumEnvelopeBytes else {
                replyBox.call(nil, error("The XPC response exceeds the size limit."))
                return
            }
            replyBox.call(encoded, nil)
        } catch {
            replyBox.call(nil, self.error(error.localizedDescription))
        }
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "dev.pxestudio.xpc", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private extension DaemonXPCRequestKind {
    var workClass: XPCWorkClass {
        switch self {
        case .snapshot, .listLibrarySources, .stop, .heartbeat: .control
        case .diagnostics: .diagnostics
        case .importImage: .importDescriptor
        case .claimManagementOwner, .start, .preflightImageRemoval, .removeImage,
             .upsertLibrarySource, .removeLibrarySource, .commitLibrarySourceScan: .mutation
        }
    }
}

private final class XPCConnectionTaskRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var completedBeforeRegistration: Set<UUID> = []
    private var invalidated = false

    func register(_ task: Task<Void, Never>, id: UUID) {
        let shouldCancel = lock.withLock { () -> Bool in
            if completedBeforeRegistration.remove(id) != nil { return false }
            if invalidated { return true }
            tasks[id] = task
            return false
        }
        if shouldCancel { task.cancel() }
    }

    func complete(_ id: UUID) {
        lock.withLock {
            if tasks.removeValue(forKey: id) == nil, !invalidated {
                completedBeforeRegistration.insert(id)
                if completedBeforeRegistration.count > 64 {
                    completedBeforeRegistration.removeAll(keepingCapacity: true)
                }
            }
        }
    }

    func cancelAll() {
        let running = lock.withLock { () -> [Task<Void, Never>] in
            invalidated = true
            completedBeforeRegistration.removeAll(keepingCapacity: false)
            let running = Array(tasks.values)
            tasks.removeAll(keepingCapacity: false)
            return running
        }
        for task in running { task.cancel() }
    }
}

private final class XPCReplyBox: @unchecked Sendable {
    private let reply: (Data?, NSError?) -> Void

    init(_ reply: @escaping (Data?, NSError?) -> Void) {
        self.reply = reply
    }

    func call(_ data: Data?, _ error: NSError?) {
        reply(data, error)
    }
}

public final class ServiceXPCClient: @unchecked Sendable {
    public let machServiceName: String
    private let connection: NSXPCConnection

    public init(
        machServiceName: String = PXEDaemonXPCListener.defaultMachServiceName,
        helperRequirement: String? = nil
    ) {
        self.machServiceName = machServiceName
        connection = NSXPCConnection(machServiceName: machServiceName, options: .privileged)
        let requirement = helperRequirement
            ?? (try? XPCClientCodeSigningValidator.siblingRequirement(bundleIdentifier: "dev.pxestudio.daemon"))
            ?? "identifier \"dev.pxestudio.daemon\" and anchor apple generic and certificate leaf[subject.OU] = \"UNCONFIGURED\""
        connection.setCodeSigningRequirement(requirement)
        connection.remoteObjectInterface = NSXPCInterface(with: PXEDaemonXPCProtocol.self)
    }

    public func resume() { connection.resume() }
    public func invalidate() { connection.invalidate() }

    public func negotiateVersion(_ version: Int = BackendCapabilities.protocolVersion) async throws -> Int {
        return try await withCheckedThrowingContinuation { continuation in
            let gate = XPCContinuationGate(continuation)
            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                gate.resume(throwing: error)
            }) as? PXEDaemonXPCProtocol else {
                gate.resume(throwing: ServiceError.invalidConfiguration("The privileged helper is unavailable."))
                return
            }
            proxy.negotiateVersion(version) { negotiated, error in
                if let error { gate.resume(throwing: error) }
                else { gate.resume(returning: negotiated) }
            }
        }
    }

    public func send(_ request: DaemonXPCRequest) async throws -> DaemonXPCResponse {
        let encoded = try JSONEncoder().encode(request)
        let responseData: Data = try await withCheckedThrowingContinuation { continuation in
            let gate = XPCContinuationGate(continuation)
            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                gate.resume(throwing: error)
            }) as? PXEDaemonXPCProtocol else {
                gate.resume(throwing: ServiceError.invalidConfiguration("The privileged helper is unavailable."))
                return
            }
            proxy.sendRequest(encoded) { data, error in
                if let error { gate.resume(throwing: error) }
                else if let data { gate.resume(returning: data) }
                else { gate.resume(throwing: ServiceError.invalidConfiguration("The helper returned no response.")) }
            }
        }
        let response = try JSONDecoder().decode(DaemonXPCResponse.self, from: responseData)
        try response.validate(for: request)
        if let message = response.errorMessage {
            throw ServiceError.invalidConfiguration(message)
        }
        return response
    }

    public func send<Payload: Encodable & Sendable>(
        kind: DaemonXPCRequestKind,
        payload: Payload,
        commandID: UUID = UUID()
    ) async throws -> DaemonXPCResponse {
        try await send(DaemonXPCRequest(
            commandID: commandID,
            kind: kind,
            payload: try JSONEncoder().encode(payload)
        ))
    }

    public func importImage<Payload: Encodable & Sendable>(
        readOnlyFileHandle: FileHandle,
        payload: Payload,
        commandID: UUID = UUID()
    ) async throws -> DaemonXPCResponse {
        let request = DaemonXPCRequest(
            commandID: commandID,
            kind: .importImage,
            payload: try JSONEncoder().encode(payload)
        )
        let encoded = try JSONEncoder().encode(request)
        let responseData: Data = try await withCheckedThrowingContinuation { continuation in
            let gate = XPCContinuationGate(continuation)
            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                gate.resume(throwing: error)
            }) as? PXEDaemonXPCProtocol else {
                gate.resume(throwing: ServiceError.invalidConfiguration("The privileged helper is unavailable."))
                return
            }
            proxy.importImage(encoded, readOnlyFileHandle: readOnlyFileHandle) { data, error in
                if let error { gate.resume(throwing: error) }
                else if let data { gate.resume(returning: data) }
                else { gate.resume(throwing: ServiceError.invalidConfiguration("The helper returned no response.")) }
            }
        }
        let response = try JSONDecoder().decode(DaemonXPCResponse.self, from: responseData)
        try response.validate(for: request)
        if let message = response.errorMessage { throw ServiceError.invalidConfiguration(message) }
        return response
    }

}

private final class XPCContinuationGate<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?

    init(_ continuation: CheckedContinuation<Value, Error>) {
        self.continuation = continuation
    }

    func resume(returning value: Value) {
        take()?.resume(returning: value)
    }

    func resume(throwing error: Error) {
        take()?.resume(throwing: error)
    }

    private func take() -> CheckedContinuation<Value, Error>? {
        lock.withLock {
            defer { continuation = nil }
            return continuation
        }
    }
}
