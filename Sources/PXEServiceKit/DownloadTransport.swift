import Darwin
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct URLSessionDownloadTransport: DownloadTransport, @unchecked Sendable {
    private let configuration: URLSessionConfiguration

    public init() {
        configuration = .ephemeral
    }

    init(configuration: URLSessionConfiguration) {
        self.configuration = configuration
    }

    public func transfer(
        _ request: DownloadTransferRequest,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        try await transfer(request, attempt: nil, progress: progress)
    }

    func transfer(
        _ request: DownloadTransferRequest,
        attempt: DownloadTransferAttempt?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult {
        let transfer = try URLSessionFileTransfer(
            request: request,
            attempt: attempt,
            configuration: configuration,
            progress: progress
        )
        return try await withTaskCancellationHandler {
            try await transfer.start()
        } onCancel: {
            transfer.cancel()
        }
    }

    // openDestination validates the immutable transfer before a request
    // is created. Keep the range and its validator on the same request.
    static func initialRequest(for request: DownloadTransferRequest) -> URLRequest {
        var urlRequest = URLRequest(url: request.sourceURL)
        urlRequest.httpMethod = "GET"
        urlRequest.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        urlRequest.setValue("IPXease", forHTTPHeaderField: "User-Agent")
        if request.resumeOffset > 0, let etag = request.strongETag {
            urlRequest.setValue("bytes=\(request.resumeOffset)-", forHTTPHeaderField: "Range")
            urlRequest.setValue(etag, forHTTPHeaderField: "If-Range")
        }
        return urlRequest
    }

    static func openDestination(_ request: DownloadTransferRequest) throws -> FileHandle {
        try request.validate()
        // The manager removes stale partials before a restart. Open without
        // truncation so fstat can reject an unexpected size or link safely.
        // A resumed transfer must find its original file.
        let flags = O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
            | (request.resumeOffset == 0 ? O_CREAT : 0)
        let descriptor = Darwin.open(request.destinationURL.path, flags, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw DownloadTransportError.unsafeDestination }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == geteuid(),
              metadata.st_nlink == 1,
              Int64(metadata.st_size) == request.resumeOffset else {
            Darwin.close(descriptor)
            throw DownloadTransportError.unsafeDestination
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do { try handle.seek(toOffset: UInt64(request.resumeOffset)) }
        catch {
            try? handle.close()
            throw DownloadTransportError.unsafeDestination
        }
        return handle
    }
}

extension URLSessionDownloadTransport: CheckpointingDownloadTransport {}

private final class URLSessionFileTransfer: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let request: DownloadTransferRequest
    private let attempt: DownloadTransferAttempt?
    private var resumeETag: String?
    private let configuration: URLSessionConfiguration
    private let progress: @Sendable (Int64) -> Void
    private let lock = NSLock()
    // File I/O, including cancellation cleanup, belongs to this serial queue
    // whether or not the response supports checkpoints.
    private let delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "org.pxestudio.download-transfer"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private var inactive: Bool { lock.withLock { completed || cancellationRequested } }
    private let fileHandle: FileHandle
    private var continuation: CheckedContinuation<DownloadTransferResult, Error>?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var response: HTTPURLResponse?
    private var receivedByteCount: Int64
    private var redirectCount = 0
    private var completed = false
    private var cancellationRequested = false
    private var lastReportedByteCount: Int64

    init(
        request: DownloadTransferRequest,
        attempt: DownloadTransferAttempt?,
        configuration: URLSessionConfiguration,
        progress: @escaping @Sendable (Int64) -> Void
    ) throws {
        self.request = request
        self.attempt = attempt
        self.configuration = configuration
        self.progress = progress
        self.receivedByteCount = request.resumeOffset
        self.lastReportedByteCount = request.resumeOffset
        self.fileHandle = try URLSessionDownloadTransport.openDestination(request)
        super.init()
    }

    func start() async throws -> DownloadTransferResult {
        try await withCheckedThrowingContinuation { continuation in
            let configuration = (self.configuration.copy() as? URLSessionConfiguration) ?? .ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.timeoutIntervalForRequest = 60
            configuration.timeoutIntervalForResource = 4 * 60 * 60
            configuration.httpMaximumConnectionsPerHost = 1
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
            let urlRequest = URLSessionDownloadTransport.initialRequest(for: request)
            let task = session.dataTask(with: urlRequest)
            let wasCancelled = lock.withLock { () -> Bool in
                self.session = session
                self.task = task
                if cancellationRequested || Task.isCancelled {
                    completed = true
                    return true
                }
                self.continuation = continuation
                return false
            }
            if wasCancelled {
                try? fileHandle.close()
                session.invalidateAndCancel()
                continuation.resume(throwing: DownloadTransportError.cancelled)
            } else {
                task.resume()
            }
        }
    }

    func cancel() {
        let state = lock.withLock { () -> (URLSessionDataTask?, Bool) in
            cancellationRequested = true
            return (task, continuation != nil && !completed)
        }
        state.0?.cancel()
        if state.1 {
            delegateQueue.addOperation { [self] in
                finish(.failure(DownloadTransportError.cancelled))
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard !inactive else { completionHandler(nil); return }
        redirectCount += 1
        guard redirectCount <= self.request.maximumRedirects,
              let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              self.request.allowedRedirectHosts.contains(host),
              components.user == nil, components.password == nil,
              components.fragment == nil else {
            completionHandler(nil)
            finish(.failure(DownloadTransportError.redirectRejected))
            return
        }
        // A strong ETag identifies a representation of one resource. Do not
        // forward the previous resource's If-Range to a new redirect target.
        if self.request.resumeOffset > 0 {
            completionHandler(nil)
            finish(.failure(DownloadTransportError.restartRequired))
            return
        }
        var sanitized = request
        sanitized.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        completionHandler(sanitized)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard !inactive else { completionHandler(.cancel); return }
        guard let http = response as? HTTPURLResponse,
              let finalURL = http.url,
              let components = URLComponents(url: finalURL, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              request.allowedRedirectHosts.contains(host),
              components.user == nil, components.password == nil else {
            completionHandler(.cancel)
            finish(.failure(DownloadTransportError.invalidResponse("The server returned an invalid HTTPS response.")))
            return
        }
        let directIdentity = request.allowsCheckpoint(
            finalURL: finalURL,
            redirectCount: redirectCount,
            contentEncoding: http.value(forHTTPHeaderField: "Content-Encoding")
        )
        if request.resumeOffset == 0 {
            guard http.statusCode == 200 else {
                completionHandler(.cancel)
                finish(.failure(DownloadTransportError.invalidResponse("The server returned HTTP \(http.statusCode).")))
                return
            }
        } else {
            guard directIdentity, http.statusCode == 206 else {
                completionHandler(.cancel)
                finish(.failure(DownloadTransportError.restartRequired))
                return
            }
            guard let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                  request.matchesContentRange(contentRange),
                  let etag = http.value(forHTTPHeaderField: "ETag"),
                  request.matchesResumeETag(etag) else {
                completionHandler(.cancel)
                finish(.failure(DownloadTransportError.restartRequired))
                return
            }
        }
        if http.expectedContentLength >= 0 {
            let expectedResponseBytes = request.expectedByteCount - request.resumeOffset
            guard http.expectedContentLength == expectedResponseBytes else {
                completionHandler(.cancel)
                finish(.failure(DownloadTransportError.invalidResponse("The response length disagrees with provider metadata.")))
                return
            }
        }
        if directIdentity, let etag = http.value(forHTTPHeaderField: "ETag"),
           DownloadTransferRequest.isStrongETag(etag) {
            resumeETag = etag
        }
        self.response = http
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !inactive, !data.isEmpty else { return }
        let (next, overflow) = receivedByteCount.addingReportingOverflow(Int64(data.count))
        guard !overflow, next <= request.expectedByteCount else {
            task?.cancel()
            finish(.failure(DownloadTransportError.responseTooLarge))
            return
        }
        do {
            let firstCheckpoint: Bool
            if let attempt, let resumeETag {
                firstCheckpoint = try attempt.write(next, strongETag: resumeETag) {
                    try fileHandle.write(contentsOf: data)
                }
            } else {
                try fileHandle.write(contentsOf: data)
                firstCheckpoint = false
            }
            guard !inactive else { return }
            receivedByteCount = next
            if firstCheckpoint || next - lastReportedByteCount >= 16 * 1_024 * 1_024 || next == request.expectedByteCount {
                lastReportedByteCount = next
                progress(next)
            }
        } catch DownloadTransportError.cancelled {
            finish(.failure(DownloadTransportError.cancelled))
        } catch {
            task?.cancel()
            finish(.failure(DownloadTransportError.unsafeDestination))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !inactive else {
            finish(.failure(DownloadTransportError.cancelled))
            return
        }
        if let error {
            let failure = error as NSError
            if failure.domain == NSURLErrorDomain, failure.code == NSURLErrorCancelled {
                finish(.failure(DownloadTransportError.cancelled))
            } else {
                finish(.failure(error))
            }
            return
        }
        guard let response, let finalURL = response.url else {
            finish(.failure(DownloadTransportError.invalidResponse("The transfer ended without a response.")))
            return
        }
        guard receivedByteCount == request.expectedByteCount else {
            finish(.failure(DownloadTransportError.incomplete(
                expected: request.expectedByteCount,
                actual: receivedByteCount
            )))
            return
        }
        do { try fileHandle.synchronize() }
        catch {
            finish(.failure(DownloadTransportError.unsafeDestination))
            return
        }
        let etag = response.value(forHTTPHeaderField: "ETag")
        finish(.success(.init(
            finalURL: finalURL,
            totalByteCount: receivedByteCount,
            strongETag: etag.flatMap { DownloadTransferRequest.isStrongETag($0) ? $0 : nil },
            lastModified: response.value(forHTTPHeaderField: "Last-Modified")
        )))
    }

    private func finish(_ result: Result<DownloadTransferResult, Error>) {
        let completion = lock.withLock { () -> (CheckedContinuation<DownloadTransferResult, Error>, Bool)? in
            guard !completed, let continuation else { return nil }
            completed = true
            self.continuation = nil
            return (continuation, cancellationRequested)
        }
        guard let (continuation, cancelled) = completion else { return }
        try? fileHandle.close()
        task?.cancel()
        session?.finishTasksAndInvalidate()
        continuation.resume(with: cancelled ? .failure(DownloadTransportError.cancelled) : result)
    }
}
