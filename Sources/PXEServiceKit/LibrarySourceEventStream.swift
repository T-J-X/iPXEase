import CoreServices
import Darwin
import Foundation
import PXECore

/// Uses per-device history, never the host-global event counter. Unsupported
/// or remote volumes are explicitly polled; they are not reported as watched.
public struct LibrarySourceEventStreamFactory: FolderSourceEventOpening {
    private let resolver: any LibrarySourceAccessResolving
    private let now: @Sendable () -> Date
    public init(resolver: any LibrarySourceAccessResolving = FoundationLibrarySourceAccessResolver(),
                now: @escaping @Sendable () -> Date = Date.init) {
        self.resolver = resolver
        self.now = now
    }

    @concurrent
    public func open(_ source: LibrarySource, checkpoint: FolderReconciliationCheckpoint?, unfinished: Bool,
                     onEvent: @escaping @Sendable (FolderSourceEventBatch) async -> Void) async throws -> any FolderSourceEventSession {
        try source.validateForPersistence()
        try Task.checkCancellation()
        guard source.isEnabled, !source.isAccessReleased, source.accessPolicy == .persistedBookmark else {
            throw LibrarySourceAccessError.permissionDenied
        }
        let access = try resolver.resolve(source)
        do {
            let root = access.rootURL.standardizedFileURL
            let fd = Darwin.open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard fd >= 0 else {
                if errno == EACCES || errno == EPERM { throw LibrarySourceAccessError.permissionDenied }
                if errno == ENOENT || errno == ENODEV || errno == ENOTDIR { throw LibrarySourceAccessError.volumeMissing }
                throw LibrarySourceAccessError.unavailable("The folder could not be opened without following links.")
            }
            defer { Darwin.close(fd) }
            var metadata = stat()
            guard fstat(fd, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFDIR else {
                throw LibrarySourceAccessError.unavailable("The selected folder is not a directory.")
            }
            let authority = try FolderSourceAuthority(source: source, volumeIdentifier: access.volumeIdentifierHint,
                rootDevice: UInt64(UInt32(bitPattern: metadata.st_dev)), rootFileID: UInt64(metadata.st_ino))
            try authority.requireMatches(source)
            let values = try root.resourceValues(forKeys: [.volumeURLKey, .volumeIsLocalKey])
            let relative = values.volume.flatMap { Self.eventRelativePath(rootDescriptor: fd, volumeRoot: $0) }
            let history = values.volumeIsLocal == true ? Self.historyID(device: metadata.st_dev) : nil
            let canContinue: Bool
            if let checkpoint, let history, !unfinished {
                canContinue = try checkpoint.canContinueEventHistory(source: source, liveAuthority: authority, volumeHistoryID: history)
            } else { canContinue = false }
            let since = canContinue ? checkpoint?.receipt.processedThrough?.eventID : nil
            let bridge = FolderEventDeliveryBridge(historyID: history, handler: onEvent)
            let owner = try FolderEventStreamOwner(access: access, authority: authority, device: metadata.st_dev,
                historyID: history, relativePath: relative, permitStream: values.volumeIsLocal == true && history != nil,
                since: since, requiresBaseline: !canContinue, bridge: bridge, now: now)
            var after = stat()
            guard lstat(root.path, &after) == 0, after.st_mode & S_IFMT == S_IFDIR,
                  after.st_dev == metadata.st_dev, after.st_ino == metadata.st_ino else {
                await owner.close()
                throw LibrarySourceAccessError.unavailable("The folder changed while its observation stream was opening.")
            }
            if Task.isCancelled { await owner.close(); throw CancellationError() }
            return owner
        } catch {
            access.close()
            throw error
        }
    }

    /// FSEvents subscribes to the kernel's physical device-relative path.
    /// Foundation can retain aliases such as /var even after resolving URL
    /// symlinks. Derive geometry from the already-authorized descriptor and a
    /// same-device volume descriptor; a display path never grants access.
    static func eventRelativePath(rootDescriptor: Int32, volumeRoot: URL) -> String? {
        let volumeDescriptor = Darwin.open(volumeRoot.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard volumeDescriptor >= 0 else { return nil }
        defer { Darwin.close(volumeDescriptor) }
        var rootMetadata = stat()
        var volumeMetadata = stat()
        guard fstat(rootDescriptor, &rootMetadata) == 0,
              fstat(volumeDescriptor, &volumeMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR,
              volumeMetadata.st_mode & S_IFMT == S_IFDIR,
              rootMetadata.st_dev == volumeMetadata.st_dev,
              let rootPath = descriptorPath(rootDescriptor),
              let volumePath = descriptorPath(volumeDescriptor) else { return nil }
        var rebound = stat()
        guard lstat(rootPath, &rebound) == 0, rebound.st_mode & S_IFMT == S_IFDIR,
              rebound.st_dev == rootMetadata.st_dev, rebound.st_ino == rootMetadata.st_ino else { return nil }
        let components = (rootPath as NSString).pathComponents
        let volumeComponents = (volumePath as NSString).pathComponents
        guard !volumeComponents.isEmpty, components.starts(with: volumeComponents) else { return nil }
        return components.dropFirst(volumeComponents.count).joined(separator: "/")
    }

    private static func descriptorPath(_ descriptor: Int32) -> String? {
        var bytes = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return bytes.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress, fcntl(descriptor, F_GETPATH, base) == 0 else { return nil }
            return String(cString: base)
        }
    }

    /// Despite the CFAbsoluteTime typedef, this FSEvents API requires POSIX
    /// seconds since 1970 (selected SDK FSEvents.h function contract).
    static func deviceCursor(device: dev_t, historyID: UUID, at date: Date,
                             lastEventID: @Sendable (dev_t, CFAbsoluteTime) -> UInt64) -> FolderEventCursor? {
        let id = lastEventID(device, date.timeIntervalSince1970)
        guard id > 0, id < UInt64.max else { return nil }
        return .init(volumeHistoryID: historyID, eventID: id)
    }

    fileprivate static func historyID(device: dev_t) -> UUID? {
        guard let value = FSEventsCopyUUIDForDevice(device), let text = CFUUIDCreateString(nil, value) else { return nil }
        return UUID(uuidString: text as String)
    }
}

/// One pending delivery plus one owned task bounds callback bursts. The lock
/// protects all mutable state and no caller holds it across an async boundary.
final class FolderEventDeliveryBridge: @unchecked Sendable {
    let historyID: UUID?
    private let handler: @Sendable (FolderSourceEventBatch) async -> Void
    private let lock = NSLock()
    private var pending: FolderSourceEventBatch?
    private var worker: Task<Void, Never>?
    private var closed = false

    init(historyID: UUID?, handler: @escaping @Sendable (FolderSourceEventBatch) async -> Void) {
        self.historyID = historyID
        self.handler = handler
    }

    func receive(count: Int, flags: UnsafePointer<FSEventStreamEventFlags>, ids: UnsafePointer<FSEventStreamEventId>) {
        var highest: UInt64 = 0
        var baseline = false
        var rootChanged = false
        var relevant = false
        let lossMask = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs |
            kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped |
            kFSEventStreamEventFlagEventIdsWrapped)
        for index in 0..<count {
            let flag = flags[index]
            let root = flag & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0
            let loss = flag & lossMask != 0
            // A history-complete marker alone is not a filesystem change.
            if flag & ~FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone) != 0 || flag == 0 {
                relevant = true
            }
            baseline = baseline || loss || root
            rootChanged = rootChanged || root
            if ids[index] > 0 && ids[index] < UInt64.max { highest = max(highest, ids[index]) }
        }
        guard relevant || baseline else { return }
        let cursor = historyID.flatMap { highest > 0 ? FolderEventCursor(volumeHistoryID: $0, eventID: highest) : nil }
        enqueue(.init(cursor: cursor, requiresBaseline: baseline, rootChanged: rootChanged))
    }

    private func enqueue(_ batch: FolderSourceEventBatch) {
        lock.withLock {
            guard !closed else { return }
            pending = pending.map { $0.merging(batch) } ?? batch
            guard worker == nil else { return }
            worker = Task { [self] in await drain() }
        }
    }

    private func drain() async {
        while let next = lock.withLock({ () -> FolderSourceEventBatch? in
            guard !closed, let batch = pending else { worker = nil; return nil }
            pending = nil
            return batch
        }) {
            await handler(next)
        }
    }

    func close() async {
        let task = lock.withLock { () -> Task<Void, Never>? in
            closed = true
            pending = nil
            worker?.cancel()
            return worker
        }
        await task?.value
    }
}

/// The opaque C stream is initialized before publication, then touched only on
/// its serial queue for teardown. The lock owns the single shared close task.
private final class FolderEventStreamOwner: FolderSourceEventSession, @unchecked Sendable {
    let authority: FolderSourceAuthority
    let observationMode: FolderObservationMode
    let requiresBaseline: Bool
    private let device: dev_t
    private let historyID: UUID?
    private let access: ResolvedLibrarySourceAccess
    private let bridge: FolderEventDeliveryBridge
    private let now: @Sendable () -> Date
    private let queue: DispatchQueue
    private let queueKey: DispatchSpecificKey<UInt8>
    private let lock = NSLock()
    private var stream: FSEventStreamRef?
    private var closeTask: Task<Void, Never>?

    init(access: ResolvedLibrarySourceAccess, authority: FolderSourceAuthority, device: dev_t,
         historyID: UUID?, relativePath: String?, permitStream: Bool, since: UInt64?,
         requiresBaseline: Bool, bridge: FolderEventDeliveryBridge, now: @escaping @Sendable () -> Date) throws {
        self.access = access
        self.authority = authority
        self.device = device
        self.historyID = historyID
        self.bridge = bridge
        self.now = now
        let initializedQueue = DispatchQueue(label: "dev.pxestudio.folder-events")
        let initializedQueueKey = DispatchSpecificKey<UInt8>()
        self.queue = initializedQueue
        self.queueKey = initializedQueueKey
        // Stream setup uses locals while the final mode/baseline lets are
        // still uninitialized; callbacks target the already-initialized bridge.
        initializedQueue.setSpecific(key: initializedQueueKey, value: 1)
        var created: FSEventStreamRef?
        var started = false
        if permitStream, let relativePath {
            var context = FSEventStreamContext(version: 0,
                info: Unmanaged.passUnretained(bridge).toOpaque(), retain: nil, release: nil, copyDescription: nil)
            let paths = [relativePath] as CFArray
            created = FSEventStreamCreateRelativeToDevice(nil, { _, info, count, _, flags, ids in
                guard let info else { return }
                Unmanaged<FolderEventDeliveryBridge>.fromOpaque(info).takeUnretainedValue()
                    .receive(count: count, flags: flags, ids: ids)
            }, &context, device, paths, since ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.25,
                FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagFileEvents |
                    kFSEventStreamCreateFlagNoDefer))
            if let created {
                FSEventStreamSetDispatchQueue(created, initializedQueue)
                started = FSEventStreamStart(created)
                if !started { FSEventStreamInvalidate(created); FSEventStreamRelease(created) }
            }
        }
        self.stream = started ? created : nil
        self.observationMode = started ? .eventHistory : .polling
        self.requiresBaseline = requiresBaseline || !started
    }

    func captureCursor() -> FolderEventCursor? {
        guard observationMode == .eventHistory, let historyID,
              LibrarySourceEventStreamFactory.historyID(device: device) == historyID else { return nil }
        return LibrarySourceEventStreamFactory.deviceCursor(device: device, historyID: historyID, at: now()) { device, time in
            FSEventsGetLastEventIdForDeviceBeforeTime(device, time)
        }
    }

    func close() async {
        let task = lock.withLock { () -> Task<Void, Never> in
            if let closeTask { return closeTask }
            let task = Task { [self] in
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    queue.async { [self] in
                        tearDownStream()
                        continuation.resume()
                    }
                }
                await bridge.close()
                access.close()
            }
            closeTask = task
            return task
        }
        await task.value
    }

    private func tearDownStream() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    deinit {
        // A forgotten stop still cannot leave a C callback with a dead context.
        if DispatchQueue.getSpecific(key: queueKey) != nil { tearDownStream() }
        else { queue.sync { tearDownStream() } }
        access.close()
    }
}
