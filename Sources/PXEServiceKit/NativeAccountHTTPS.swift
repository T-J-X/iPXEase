import Foundation
import PXECore

public struct NativeAccountHTTPRequest: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let url: URL
    public let method: String
    public let headers: [String: String]
    public let body: Data?
    public let maximumResponseBytes: Int
    public let timeout: TimeInterval
    public var description: String { "NativeAccountHTTPRequest(redacted)" }
    public var debugDescription: String { description }

    public init(configuration: NativeAccountConfiguration, url: URL, method: String,
        headers: [String: String], body: Data?, maximumResponseBytes: Int) throws {
        guard configuration.permitsRequest(url), ["GET", "POST"].contains(method),
              method != "GET" || body == nil, (body?.count ?? 0) <= 65_536,
              (1...3_100_000).contains(maximumResponseBytes),
              Set(headers.keys).isSubset(of: ["Accept", "Content-Type", "Authorization"]),
              headers.values.allSatisfy({ value in
                  value.utf8.count <= 16_400 && value.utf8.allSatisfy { $0 >= 0x20 && $0 != 0x7f }
              }) else {
            throw NativeAccountError.invalidConfiguration
        }
        self.url = url; self.method = method; self.headers = headers; self.body = body
        self.maximumResponseBytes = maximumResponseBytes; timeout = configuration.requestTimeout
    }
}

public struct NativeAccountHTTPResponse: Sendable {
    public let status: Int
    public let body: Data
    public init(status: Int, body: Data) { self.status = status; self.body = body }
}

/// An injected transport must return only after its owned physical task has
/// ended, including cancellation. A client keeps its admission until return.
public protocol NativeAccountHTTPTransport: Sendable {
    func send(_ request: NativeAccountHTTPRequest) async throws -> NativeAccountHTTPResponse
}

/// No redirects, cookie jar, credential cache, response cache or body logging.
/// TLS trust uses the OS policy; no permissive challenge/certificate override.
public struct NativeAccountURLSessionTransport: NativeAccountHTTPTransport {
    private let makeSessionConfiguration: @Sendable () -> URLSessionConfiguration

    public init() { makeSessionConfiguration = { .ephemeral } }

    /// Package-internal test seam; production always uses an ephemeral session.
    init(makeSessionConfiguration: @escaping @Sendable () -> URLSessionConfiguration) {
        self.makeSessionConfiguration = makeSessionConfiguration
    }

    public func send(_ request: NativeAccountHTTPRequest) async throws -> NativeAccountHTTPResponse {
        let operation = AccountHTTPTransfer(request: request, makeSessionConfiguration: makeSessionConfiguration)
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await operation.start()
        } onCancel: { operation.cancel() }
    }
}

private final class AccountHTTPTransfer: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let request: NativeAccountHTTPRequest
    private let makeSessionConfiguration: @Sendable () -> URLSessionConfiguration
    private let lock = NSLock()
    private var continuation: CheckedContinuation<NativeAccountHTTPResponse, Error>?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var response: HTTPURLResponse?
    private var body = Data()
    private var failure: NativeAccountError?
    private var cancellationRequested = false
    private var completed = false

    init(request: NativeAccountHTTPRequest, makeSessionConfiguration: @escaping @Sendable () -> URLSessionConfiguration) {
        self.request = request
        self.makeSessionConfiguration = makeSessionConfiguration
        super.init()
    }

    func start() async throws -> NativeAccountHTTPResponse {
        try await withCheckedThrowingContinuation { continuation in
            let configuration = makeSessionConfiguration()
            configuration.urlCache = nil; configuration.urlCredentialStorage = nil
            configuration.httpCookieStorage = nil; configuration.httpShouldSetCookies = false
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.timeoutIntervalForRequest = request.timeout
            configuration.timeoutIntervalForResource = request.timeout
            configuration.httpMaximumConnectionsPerHost = 1
            let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1
            queue.name = "dev.pxestudio.account-https"
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
            var urlRequest = URLRequest(url: request.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: request.timeout)
            urlRequest.httpMethod = request.method; urlRequest.httpBody = request.body
            for (key, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: key) }
            urlRequest.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            let task = session.dataTask(with: urlRequest)
            let cancelled = lock.withLock { () -> Bool in
                self.session = session; self.task = task; self.continuation = continuation
                return cancellationRequested
            }
            // Even a pre-start cancellation resumes only via didComplete. This
            // retains admission until URLSession releases the owned task.
            if cancelled { task.cancel() }
            task.resume()
        }
    }

    func cancel() {
        let task = lock.withLock { () -> URLSessionDataTask? in
            cancellationRequested = true
            if failure == nil { failure = .cancelled }
            return self.task
        }
        task?.cancel()
    }

    private func reject(_ error: NativeAccountError) {
        let task = lock.withLock { () -> URLSessionDataTask? in
            if failure == nil { failure = error }
            return self.task
        }
        task?.cancel()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil); reject(.redirectRejected)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            completionHandler(.performDefaultHandling, nil)
        } else { completionHandler(.cancelAuthenticationChallenge, nil) }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
        didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.url?.absoluteString == request.url.absoluteString,
              (100...599).contains(http.statusCode) else {
            completionHandler(.cancel); reject(.invalidResponse); return
        }
        guard http.expectedContentLength < 0 || http.expectedContentLength <= Int64(request.maximumResponseBytes) else {
            completionHandler(.cancel); reject(.responseTooLarge); return
        }
        // Error bodies are bounded and discarded by the typed client; their
        // server-supplied detail is never copied into user-visible diagnostics.
        if (200...299).contains(http.statusCode) {
            let mime = http.mimeType?.lowercased()
            guard mime == "application/json" else {
                completionHandler(.cancel); reject(.invalidResponse); return
            }
        }
        lock.withLock { self.response = http }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let overflow = lock.withLock { () -> Bool in
            guard failure == nil, !completed else { return false }
            guard data.count <= request.maximumResponseBytes - body.count else { return true }
            body.append(data); return false
        }
        if overflow { reject(.responseTooLarge) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let terminal = lock.withLock { () -> (CheckedContinuation<NativeAccountHTTPResponse, Error>?, Result<NativeAccountHTTPResponse, Error>) in
            guard !completed else { return (nil, .failure(NativeAccountError.invalidResponse)) }
            completed = true
            let result: Result<NativeAccountHTTPResponse, Error>
            if let failure { result = .failure(failure) }
            else if error != nil { result = .failure(NativeAccountError.invalidResponse) }
            else if let response { result = .success(.init(status: response.statusCode, body: body)) }
            else { result = .failure(NativeAccountError.invalidResponse) }
            let owned = continuation; continuation = nil; self.task = nil; self.session = nil
            body.removeAll(keepingCapacity: false)
            return (owned, result)
        }
        session.finishTasksAndInvalidate()
        terminal.0?.resume(with: terminal.1)
    }
}
