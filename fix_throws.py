import re

# Fix ManagedLibrary.swift
path = "Sources/PXEServiceKit/ManagedLibrary.swift"
content = open(path, "r").read()

content = content.replace("public func operationRecord(_ operationID: UUID) async -> LibraryOperationRecord? {", "public func operationRecord(_ operationID: UUID) async throws -> LibraryOperationRecord? {")
content = content.replace("await operationJournal.record(operationID)", "try await operationJournal.record(operationID)")

content = content.replace("public func operationRecords(includeTerminal: Bool = true) async -> [LibraryOperationRecord] {", "public func operationRecords(includeTerminal: Bool = true) async throws -> [LibraryOperationRecord] {")
content = content.replace("await operationJournal.records(includeTerminal: includeTerminal)", "try await operationJournal.records(includeTerminal: includeTerminal)")

content = content.replace("for record in await operationJournal.records(includeTerminal: false) {", "for record in try await operationJournal.records(includeTerminal: false) {")
content = content.replace("return await operationJournal.records(includeTerminal: false)", "return try await operationJournal.records(includeTerminal: false)")
content = content.replace("guard await operationJournal.records(includeTerminal: false).isEmpty else {", "guard try await operationJournal.records(includeTerminal: false).isEmpty else {")

open(path, "w").write(content)

# Fix DaemonServiceRuntime.swift
path = "Sources/PXEServiceKit/DaemonServiceRuntime.swift"
content = open(path, "r").read()

content = content.replace("guard (await library.operationRecords(includeTerminal: false)).isEmpty else {", "guard (try await library.operationRecords(includeTerminal: false)).isEmpty else {")
content = content.replace("return await library.operationRecords(includeTerminal: false)", "return try await library.operationRecords(includeTerminal: false)")

open(path, "w").write(content)

print("Fixed throws")
