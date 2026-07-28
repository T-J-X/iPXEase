import re

content = open("Sources/PXEServiceKit/OperationJournal.swift", "r").read()

content = content.replace("guard var record = recordsByID[operationID] else {", "var records = try await getRecords()\n        guard var record = records[operationID] else {")
content = content.replace("recordsByID[operationID] = record\n        try await persistResolvingOutcome()", "records[operationID] = record\n        try await persistResolvingOutcome(records)")

open("Sources/PXEServiceKit/OperationJournal.swift", "w").write(content)
print("Rewrote OperationJournal.swift chunks")
