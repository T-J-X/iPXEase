import Foundation
import PXECore

public actor EventBus {
    public let catalogStore: CatalogStore
    private var subscriptions: [UUID: AsyncStream<PXECore.SystemEvent>.Continuation] = [:]
    
    public init(catalogStore: CatalogStore) {
        self.catalogStore = catalogStore
    }
    
    public func publish(event: PXECore.SystemEvent) async throws {
        switch event {
        case .audit(let audit):
            try await catalogStore.insertAuditEvent(audit)
        case .sessionEvent(let sessionEvent, let sessionID):
            try await catalogStore.insertSessionEvent(sessionEvent, sessionID: sessionID)
        }
        
        for continuation in subscriptions.values {
            continuation.yield(event)
        }
    }
    
    public func publish(clientSession: PXECore.ClientSession) async throws {
        try await catalogStore.insertClientSession(clientSession)
    }
    
    public func publish(transferSample: PXECore.TransferSample) async throws {
        try await catalogStore.insertTransferSample(transferSample)
    }
    
    public func subscribe(cursor: UUID? = nil) -> AsyncStream<PXECore.SystemEvent> {
        let subscriptionID = UUID()
        let stream = AsyncStream<PXECore.SystemEvent> { continuation in
            subscriptions[subscriptionID] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { [weak self] in
                    await self?.removeSubscription(id: subscriptionID)
                }
            }
        }
        // In a full implementation, we'd replay from the cursor here.
        return stream
    }
    
    private func removeSubscription(id: UUID) {
        subscriptions.removeValue(forKey: id)
    }
}
