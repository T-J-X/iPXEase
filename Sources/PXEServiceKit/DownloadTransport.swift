import Darwin
import Foundation
import PXECore

public enum DownloadTransportError: Error, LocalizedError, Sendable, Equatable {
    case invalidRequest(String)
    case unsafeDestination
    case redirectRejected
    case invalidResponse(String)
    case restartRequired
    case responseTooLarge
    case incomplete(expected: Int64, actual: Int64)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidRequest(let message): message
        case .unsafeDestination: "The managed download destination is not a safe regular file."
        case .redirectRejected: "The download redirect left the provider's HTTPS host policy."
        case .invalidResponse(let message): message
        case .restartRequired: "The partial response validator changed; the download must restart safely."
        case .responseTooLarge: "The download exceeded the provider's declared byte count."
        case .incomplete(let expected, let actual):
            "The download ended at \(actual) bytes; \(expected) bytes were expected."
        case .cancelled: "The download transfer was cancelled."
        }
    }

    public var permitsMirrorRetry: Bool {
        switch self {
        case .redirectRejected, .invalidResponse, .incomplete: true
        case .invalidRequest, .unsafeDestination, .restartRequired, .responseTooLarge, .cancelled: false
        }
    }
}

public struct DownloadTransferRequest: Sendable, Equatable {
    public var sourceURL: URL
    public var allowedRedirectHosts: Set<String>
    public var destinationURL: URL
    public var expectedByteCount: Int64
    public var resumeOffset: Int64
    public var strongETag: String?
    public var maximumRedirects: Int

    public init(
        sourceURL: URL,
        allowedRedirectHosts: Set<String>,
        destinationURL: URL,
        expectedByteCount: Int64,
        resumeOffset: Int64 = 0,
        strongETag: String? = nil,
        maximumRedirects: Int = 5
    ) {
        self.sourceURL = sourceURL
        self.allowedRedirectHosts = allowedRedirectHosts
        self.destinationURL = destinationURL
        self.expectedByteCount = expectedByteCount
        self.resumeOffset = resumeOffset
        self.strongETag = strongETag
        self.maximumRedirects = maximumRedirects
    }

    public func validate() throws {
        guard let components = URLComponents(url: sourceURL, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              components.user == nil, components.password == nil,
              components.fragment == nil,
              allowedRedirectHosts.contains(host),
              !allowedRedirectHosts.isEmpty, allowedRedirectHosts.count <= 16,
              allowedRedirectHosts.allSatisfy(Self.validHost),
              destinationURL.isFileURL,
              expectedByteCount > 0,
              resumeOffset >= 0, resumeOffset < expectedByteCount,
              (0...8).contains(maximumRedirects),
              strongETag.map(Self.isStrongETag) ?? (resumeOffset == 0) else {
            throw DownloadTransportError.invalidRequest("The bounded HTTPS transfer request is invalid.")
        }
    }

    public static func isStrongETag(_ value: String) -> Bool {
        guard value.count >= 3 && value.utf8.count <= 512,
              !value.hasPrefix("W/"),
              value.first == "\"",
              value.last == "\"" else {
            return false
        }
        let inner = value[value.index(after: value.startIndex)..<value.index(before: value.endIndex)]
        guard !inner.isEmpty else { return false }
        return inner.unicodeScalars.allSatisfy { scalar in
            guard (0x21...0x7E).contains(scalar.value) else { return false }
            return scalar != "\"" && scalar != "\\"
        }
    }

    private static func validHost(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 253 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46
        }
    }
}

public struct DownloadTransferResult: Sendable, Equatable {
    public var finalURL: URL
    public var totalByteCount: Int64
    public var strongETag: String?
    public var lastModified: String?

    public init(
        finalURL: URL,
        totalByteCount: Int64,
        strongETag: String?,
        lastModified: String?
    ) {
        self.finalURL = finalURL
        self.totalByteCount = totalByteCount
        self.strongETag = strongETag
        self.lastModified = lastModified
    }
}

public protocol DownloadTransport: Sendable {
    func transfer(
        _ request: DownloadTransferRequest,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult
}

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
        try request.validate()
        let transfer = try URLSessionFileTransfer(
            request: request,
            configuration: configuration,
            progress: progress
        )
        return try await withTaskCancellationHandler {
            try await transfer.start()
        } onCancel: {
            transfer.cancel()
        }
    }
}

private final class URLSessionFileTransfer: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let request: DownloadTransferRequest
    private let configuration: URLSessionConfiguration
    private let progress: @Sendable (Int64) -> Void
    private let lock = NSLock()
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
        configuration: URLSessionConfiguration,
        progress: @escaping @Sendable (Int64) -> Void
    ) throws {
        self.request = request
        self.configuration = configuration
        self.progress = progress
        self.receivedByteCount = request.resumeOffset
        self.lastReportedByteCount = request.resumeOffset
        self.fileHandle = try Self.openDestination(request)
        super.init()
    }

    func start() async throws -> DownloadTransferResult {
        try await withCheckedThrowingContinuation { continuation in
            let queue = OperationQueue()
            queue.name = "org.pxestudio.download-transfer"
            queue.maxConcurrentOperationCount = 1
            let configuration = (self.configuration.copy() as? URLSessionConfiguration) ?? .ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.timeoutIntervalForRequest = 60
            configuration.timeoutIntervalForResource = 4 * 60 * 60
            configuration.httpMaximumConnectionsPerHost = 1
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
            self.session = session
            var urlRequest = URLRequest(url: request.sourceURL)
            urlRequest.httpMethod = "GET"
            urlRequest.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            urlRequest.setValue("PXE-Studio/0.1", forHTTPHeaderField: "User-Agent")
            if request.resumeOffset > 0, let etag = request.strongETag {
                urlRequest.setValue("bytes=\(request.resumeOffset)-", forHTTPHeaderField: "Range")
                urlRequest.setValue(etag, forHTTPHeaderField: "If-Range")
            }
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
        if state.1 { finish(.failure(DownloadTransportError.cancelled)) }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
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
        var sanitized = request
        sanitized.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if self.request.resumeOffset > 0, let etag = self.request.strongETag {
            sanitized.setValue("bytes=\(self.request.resumeOffset)-", forHTTPHeaderField: "Range")
            sanitized.setValue(etag, forHTTPHeaderField: "If-Range")
        }
        completionHandler(sanitized)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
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
        if request.resumeOffset == 0 {
            guard http.statusCode == 200 else {
                completionHandler(.cancel)
                finish(.failure(DownloadTransportError.invalidResponse("The server returned HTTP \(http.statusCode).")))
                return
            }
        } else {
            guard http.statusCode == 206 else {
                completionHandler(.cancel)
                finish(.failure(DownloadTransportError.restartRequired))
                return
            }
            guard let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
                  Self.validContentRange(
                    contentRange,
                    expectedStart: request.resumeOffset,
                    expectedTotal: request.expectedByteCount
                  ),
                  let etag = http.value(forHTTPHeaderField: "ETag"),
                  etag == request.strongETag,
                  DownloadTransferRequest.isStrongETag(etag) else {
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
        self.response = http
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }
        let next = receivedByteCount + Int64(data.count)
        guard next >= receivedByteCount, next <= request.expectedByteCount else {
            task?.cancel()
            finish(.failure(DownloadTransportError.responseTooLarge))
            return
        }
        do {
            try fileHandle.write(contentsOf: data)
            receivedByteCount = next
            if next - lastReportedByteCount >= 16 * 1_024 * 1_024 || next == request.expectedByteCount {
                lastReportedByteCount = next
                progress(next)
            }
        } catch {
            task?.cancel()
            finish(.failure(DownloadTransportError.unsafeDestination))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            if (error as NSError).code == NSURLErrorCancelled {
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
        let continuation: CheckedContinuation<DownloadTransferResult, Error>? = lock.withLock {
            guard !completed else { return nil }
            completed = true
            let value = self.continuation
            self.continuation = nil
            return value
        }
        guard let continuation else { return }
        try? fileHandle.close()
        task?.cancel()
        session?.finishTasksAndInvalidate()
        continuation.resume(with: result)
    }

    private static func openDestination(_ request: DownloadTransferRequest) throws -> FileHandle {
        let flags = O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_CREAT | (request.resumeOffset == 0 ? O_TRUNC : 0)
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

    private static func validContentRange(
        _ value: String,
        expectedStart: Int64,
        expectedTotal: Int64
    ) -> Bool {
        guard value.hasPrefix("bytes ") else { return false }
        let rangeAndTotal = value.dropFirst(6).split(separator: "/", omittingEmptySubsequences: false)
        guard rangeAndTotal.count == 2,
              let total = Int64(rangeAndTotal[1]), total == expectedTotal else { return false }
        let bounds = rangeAndTotal[0].split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2,
              let start = Int64(bounds[0]), let end = Int64(bounds[1]) else { return false }
        return start == expectedStart && end >= start && end == expectedTotal - 1
    }
}
