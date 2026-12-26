import Foundation
import PXECore

/// Editable policy is local until one explicit Apply. Background observation
/// revisions may be rebased only when all saved configuration is unchanged.
struct StudioFolderSourceDraft: Equatable {
    let baseline: StudioLibrarySource
    var name: String
    var isEnabled: Bool
    var isRecursive: Bool
    var accessPolicy: StudioLibrarySourceAccessPolicy
    var includeText: String
    var excludeText: String

    init(source: StudioLibrarySource) {
        baseline = source
        name = source.name
        isEnabled = source.isEnabled
        isRecursive = source.isRecursive
        accessPolicy = source.accessPolicy
        includeText = source.includePatterns.joined(separator: "\n")
        excludeText = source.excludePatterns.joined(separator: "\n")
    }
    var hasChanges: Bool { self != Self(source: baseline) }
    func savedConfigurationMatches(_ current: StudioLibrarySource) -> Bool {
        current.id == baseline.id && current.name == baseline.name &&
            current.isEnabled == baseline.isEnabled && current.isRecursive == baseline.isRecursive &&
            current.accessPolicy == baseline.accessPolicy && current.includePatterns == baseline.includePatterns &&
            current.excludePatterns == baseline.excludePatterns && current.bookmarkSHA256 == baseline.bookmarkSHA256 &&
            current.isAccessReleased == baseline.isAccessReleased && current.sortOrder == baseline.sortOrder &&
            current.volumeIdentifierHint == baseline.volumeIdentifierHint
    }
    func materialized(current: StudioLibrarySource, at: Date) throws -> StudioLibrarySource {
        guard savedConfigurationMatches(current) else {
            throw LibrarySourceContractError.invalid("This folder's saved settings changed. Cancel to load them, then review your edits again.")
        }
        guard let patterns = StudioLibrarySourcePatternPresentation.parse(includeText: includeText, excludeText: excludeText) else {
            throw LibrarySourceContractError.invalid(StudioLibrarySourcePatternPresentation.validationError(
                includeText: includeText, excludeText: excludeText) ?? "Review the folder's file patterns.")
        }
        guard !isEnabled || !current.isAccessReleased else {
            throw LibrarySourceContractError.invalid("Reconnect this folder before enabling scanning. You can keep it disabled.")
        }
        var result = current
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.isEnabled = isEnabled
        result.isRecursive = isRecursive
        result.accessPolicy = accessPolicy
        result.includePatterns = patterns.include
        result.excludePatterns = patterns.exclude
        result.updatedAt = at
        if !result.isAccessReleased {
            result.availability = .unknown
            result.errorCode = nil
            result.errorMessage = nil
        }
        // This exact value is submitted; bookmarks/identities/history are
        // preserved from current state, not reconstructed from display hints.
        try result.asCore().validateForPersistence()
        return result
    }
}

struct StudioFolderPageRequest: Hashable, Sendable {
    enum Navigation: Hashable, Sendable { case first, next, previous, retry }
    let id: UUID
    let sourceID: UUID
    let sourceRevision: UInt64
    let query: String
    let cursor: FolderObservationPageCursor?
    let navigation: Navigation
}

/// One committed page and at most 32 prior cursors. No accumulation of image
/// rows across pages. Retained data remains visible during failures/reloads.
struct StudioFolderPageWindow: Equatable {
    static let maximumPreviousCursors = 32
    private(set) var page: FolderObservationPage?
    private(set) var query = ""
    private(set) var pageNumber = 1
    private(set) var currentCursor: FolderObservationPageCursor?
    private(set) var previousCursors: [FolderObservationPageCursor?] = []
    private(set) var request: StudioFolderPageRequest?
    private(set) var isLoading = false
    private(set) var failure: String?
    var isCurrentContext: Bool {
        guard let page, let request else { return false }
        return page.sourceID == request.sourceID && page.sourceRevision == request.sourceRevision && query == request.query
    }
    var canGoNext: Bool { !isLoading && isCurrentContext && page?.nextCursor != nil }
    var canGoPrevious: Bool { !isLoading && isCurrentContext && !previousCursors.isEmpty }

    mutating func first(sourceID: UUID, revision: UInt64, query: String = "") -> StudioFolderPageRequest {
        begin(.init(id: UUID(), sourceID: sourceID, sourceRevision: revision, query: query,
                    cursor: nil, navigation: .first))
    }
    mutating func next() -> StudioFolderPageRequest? {
        guard canGoNext, let page, let cursor = page.nextCursor else { return nil }
        return begin(.init(id: UUID(), sourceID: page.sourceID, sourceRevision: page.sourceRevision,
                           query: query, cursor: cursor, navigation: .next))
    }
    mutating func previous() -> StudioFolderPageRequest? {
        guard canGoPrevious, let page else { return nil }
        return begin(.init(id: UUID(), sourceID: page.sourceID, sourceRevision: page.sourceRevision,
                           query: query, cursor: previousCursors.last!, navigation: .previous))
    }
    mutating func retry() -> StudioFolderPageRequest? {
        guard !isLoading, let request else { return nil }
        return begin(.init(id: UUID(), sourceID: request.sourceID, sourceRevision: request.sourceRevision,
            query: request.query, cursor: request.cursor, navigation: request.navigation))
    }
    private mutating func begin(_ request: StudioFolderPageRequest) -> StudioFolderPageRequest {
        self.request = request
        isLoading = true
        failure = nil
        return request
    }
    @discardableResult
    mutating func accept(_ response: FolderObservationPage, for request: StudioFolderPageRequest) -> Bool {
        guard self.request == request else { return false }
        guard response.sourceID == request.sourceID, response.sourceRevision == request.sourceRevision,
              response.images.count <= FolderScanPage.maximumImages, response.totalCount >= Int64(response.images.count),
              response.images.allSatisfy({ $0.sourceID == request.sourceID }),
              response.nextCursor.map({ $0.sourceID == request.sourceID && $0.sourceRevision == request.sourceRevision &&
                  $0.query == request.query }) ?? true else {
            _ = fail("The folder results changed. Reload the first page.", for: request)
            return false
        }
        switch request.navigation {
        case .first:
            previousCursors.removeAll()
            pageNumber = 1
        case .next:
            previousCursors.append(currentCursor)
            if previousCursors.count > Self.maximumPreviousCursors { previousCursors.removeFirst() }
            pageNumber += 1
        case .previous:
            _ = previousCursors.popLast()
            pageNumber = max(1, pageNumber - 1)
        case .retry: break
        }
        currentCursor = request.cursor
        page = response
        query = request.query
        isLoading = false
        failure = nil
        return true
    }
    @discardableResult
    mutating func fail(_ message: String, for request: StudioFolderPageRequest) -> Bool {
        guard self.request == request else { return false }
        isLoading = false
        failure = message
        return true
    }
    mutating func cancelPending() {
        request = nil
        isLoading = false
    }
}
