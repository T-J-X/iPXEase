import Foundation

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
        let bytes = value.utf8
        guard (2...512).contains(bytes.count), bytes.first == 0x22, bytes.last == 0x22 else {
            return false
        }
        // RFC 9110 §8.8.3 permits an empty opaque tag and obs-text, but
        // excludes spaces, control bytes and embedded quotation marks.
        return bytes.dropFirst().dropLast().allSatisfy {
            $0 == 0x21 || (0x23...0x7E).contains($0) || $0 >= 0x80
        }
    }

    private static func validHost(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 253 && value.utf8.allSatisfy {
            (48...57).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46
        }
    }

    // Persisted job URLs omit queries. Checkpoint only representations whose
    // resource identity and byte offsets can be verified on the next launch.
    func allowsCheckpoint(finalURL: URL, redirectCount: Int, contentEncoding: String?) -> Bool {
        redirectCount == 0 && sourceURL.query == nil &&
            sourceURL.absoluteString.utf8.elementsEqual(finalURL.absoluteString.utf8) &&
            (contentEncoding?.lowercased() ?? "identity") == "identity"
    }

    // An opaque HTTP validator must match exactly. String equality alone
    // treats canonically equivalent Unicode sequences as interchangeable.
    func matchesResumeETag(_ received: String) -> Bool {
        guard let strongETag, Self.isStrongETag(received) else { return false }
        return received.utf8.elementsEqual(strongETag.utf8)
    }

    func matchesContentRange(_ value: String) -> Bool {
        // HTTP range positions contain decimal digits only. Int64 also
        // accepts signed strings, which are not valid byte positions.
        func decimal(_ text: Substring) -> Int64? {
            guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int64(text)
        }
        guard resumeOffset > 0, resumeOffset < expectedByteCount, value.hasPrefix("bytes ") else { return false }
        let parts = value.dropFirst(6).split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, decimal(parts[1]) == expectedByteCount else { return false }
        let bounds = parts[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        return bounds.count == 2 && decimal(bounds[0]) == resumeOffset && decimal(bounds[1]) == expectedByteCount - 1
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

    // The persisted job URL omits the query. Remove it before checking
    // the bounded job metadata, so large transient redirect tokens stay local
    // to the transport. Leave every other URL field for normal validation.
    var resolvedURLForCatalog: URL {
        guard var components = URLComponents(url: finalURL, resolvingAgainstBaseURL: false),
              components.percentEncodedQuery != nil else { return finalURL }
        components.percentEncodedQuery = nil
        return components.url ?? finalURL
    }

    // This optional display field cannot authorize a range request. A bad
    // header should not prevent verification of a complete, bounded transfer.
    var lastModifiedForCatalog: String? {
        guard let lastModified, lastModified.utf8.count <= 128,
              !lastModified.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !lastModified.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            return nil
        }
        return lastModified
    }
}

public protocol DownloadTransport: Sendable {
    func transfer(
        _ request: DownloadTransferRequest,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult
}

// Optional service-only refinement. Existing transports continue reporting
// byte counts without making claims about response validators.
protocol CheckpointingDownloadTransport: DownloadTransport {
    func transfer(
        _ request: DownloadTransferRequest,
        attempt: DownloadTransferAttempt?,
        progress: @escaping @Sendable (Int64) -> Void
    ) async throws -> DownloadTransferResult
}

struct DownloadResumeCheckpoint: Sendable {
    let eventID: UUID
    let byteCount: Int64
    let strongETag: String
}

// The URLSession delegate serializes successful writes. A control request
// can observe the latest one between the less frequent durable updates.
final class DownloadTransferAttempt: @unchecked Sendable {
    let eventID: UUID
    private let request: DownloadTransferRequest
    private let condition = NSCondition()
    private var controlPending = false
    private var stopped = false
    private var latest: DownloadResumeCheckpoint?

    init(eventID: UUID, request: DownloadTransferRequest) {
        self.eventID = eventID
        self.request = request
    }

    var checkpoint: DownloadResumeCheckpoint? { condition.withLock { latest } }

    // Stabilize the prefix for observation and the control transaction.
    // No lock spans an await. A stale control must let the writer continue.
    func beginControl() {
        condition.withLock { controlPending = true }
    }

    func endControl(committed: Bool) {
        condition.withLock {
            controlPending = false
            stopped = stopped || committed
            condition.broadcast()
        }
    }

    /// Called on the serial URLSession delegate queue. Report the first
    /// partial write even for transfers smaller than the 16 MiB interval.
    func write(_ count: Int64, strongETag: String, _ body: () throws -> Void) throws -> Bool {
        try condition.withLock {
            while controlPending { condition.wait() }
            guard !stopped else { throw DownloadTransportError.cancelled }
            try body()
            guard count > request.resumeOffset, count < request.expectedByteCount,
                  DownloadTransferRequest.isStrongETag(strongETag),
                  request.resumeOffset == 0 || request.matchesResumeETag(strongETag) else { return false }
            if let latest {
                guard latest.byteCount < count,
                      latest.strongETag.utf8.elementsEqual(strongETag.utf8) else { return false }
            }
            let first = latest == nil
            latest = DownloadResumeCheckpoint(eventID: eventID, byteCount: count, strongETag: strongETag)
            return first
        }
    }
}
