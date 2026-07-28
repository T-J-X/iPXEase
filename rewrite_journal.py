import re

content = open("Sources/PXEServiceKit/OperationJournal.swift", "r").read()

# Replace initialization
old_init = """    public init(journalURL: URL) throws {
        let canonical = journalURL.standardizedFileURL
        guard canonical.isFileURL, canonical.path.hasPrefix("/"), !canonical.lastPathComponent.isEmpty else {
            throw LibraryOperationJournalError.invalidRecord(
                "The operation journal requires an absolute local file path."
            )
        }
        let owner = geteuid()
        self.journalURL = canonical
        self.ownerUserID = owner
        self.recordsByID = try LibraryOperationJournalPersistence.load(from: canonical, ownerUserID: owner)
        try Self.validateRecords(recordsByID)
    }"""
new_init = """    public init(catalogStore: CatalogStore) async throws {
        self.catalogStore = catalogStore
        self.recordsByID = try await catalogStore.loadOperations()
        try Self.validateRecords(recordsByID)
    }"""
content = content.replace(old_init, new_init)

# Replace fields
content = content.replace("    public let journalURL: URL\n    private let ownerUserID: uid_t", "    public let catalogStore: CatalogStore")

# Change methods to async
methods_to_async = ["begin", "setPreparedTargets", "updateCapacityReservation", "transition", "recordPublication", "recordFailure", "noteRetry", "compactTerminalRecords"]
for method in methods_to_async:
    content = re.sub(r'public func ' + method + r'\(', r'public func ' + method + '(', content)
    content = re.sub(r'(public func ' + method + r'.*?) throws', r'\1 async throws', content, flags=re.DOTALL)

# Also compactTerminalRecordskeepingMostRecent
content = content.replace("public func compactTerminalRecords(keepingMostRecent limit: Int = 1_024) throws", "public func compactTerminalRecords(keepingMostRecent limit: Int = 1_024) async throws")

# persist() and persistResolvingOutcome()
old_persist = """    private func persist() throws {
        try Self.validateRecords(recordsByID)
        try LibraryOperationJournalPersistence.persist(
            recordsByID,
            to: journalURL,
            ownerUserID: ownerUserID
        )
    }"""
new_persist = """    private func persist() async throws {
        try Self.validateRecords(recordsByID)
        try await catalogStore.overwriteOperations(recordsByID)
    }"""
content = content.replace(old_persist, new_persist)

old_persist_res = """    private func persistResolvingOutcome() throws {
        do {
            try persist()
        } catch {
            let originalMessage = error.localizedDescription
            do {
                let reloaded = try LibraryOperationJournalPersistence.load(
                    from: journalURL,
                    ownerUserID: ownerUserID
                )
                try Self.validateRecords(reloaded)
                recordsByID = reloaded
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability was not confirmed; the visible state was reloaded and mutations are fail-stopped: \\(originalMessage)"
                )
            } catch let reloadError as LibraryOperationJournalError {
                if case .persistenceFailed = reloadError { throw reloadError }
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability was not confirmed, and reloading the visible state failed: \\(originalMessage) \\(reloadError.localizedDescription)"
                )
            } catch {
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability was not confirmed, and reloading the visible state failed: \\(originalMessage) \\(error.localizedDescription)"
                )
            }
        }
    }"""
new_persist_res = """    private func persistResolvingOutcome() async throws {
        do {
            try await persist()
        } catch {
            let originalMessage = error.localizedDescription
            do {
                let reloaded = try await catalogStore.loadOperations()
                try Self.validateRecords(reloaded)
                recordsByID = reloaded
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability was not confirmed; the visible state was reloaded and mutations are fail-stopped: \\(originalMessage)"
                )
            } catch {
                throw LibraryOperationJournalError.persistenceFailed(
                    "Operation-journal durability was not confirmed, and reloading the visible state failed: \\(originalMessage) \\(error.localizedDescription)"
                )
            }
        }
    }"""
content = content.replace(old_persist_res, new_persist_res)

# fix try persistResolvingOutcome() calls to try await
content = content.replace("try persistResolvingOutcome()", "try await persistResolvingOutcome()")
content = content.replace("try compactTerminalRecords(keepingMostRecent:", "try await compactTerminalRecords(keepingMostRecent:")


# Remove LibraryOperationJournalPersistence entirely
parts = content.split("enum LibraryOperationJournalPersistence {")
if len(parts) == 2:
    content = parts[0]

open("Sources/PXEServiceKit/OperationJournal.swift", "w").write(content)
print("Rewrote OperationJournal.swift")
