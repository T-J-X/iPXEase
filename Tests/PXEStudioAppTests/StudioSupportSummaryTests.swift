import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Connection evidence timing")
struct StudioEvidenceTimeTests {
    @Test("Only finite ages inside the inclusive evidence window are current")
    func evidenceWindow() {
        let now = Date(timeIntervalSince1970: 20_000)
        #expect(StudioEvidenceTime.isCurrent(now, at: now, lifetime: 15))
        #expect(StudioEvidenceTime.isCurrent(now.addingTimeInterval(-15), at: now, lifetime: 15))
        #expect(!StudioEvidenceTime.isCurrent(now.addingTimeInterval(-15.001), at: now, lifetime: 15))
        #expect(!StudioEvidenceTime.isCurrent(now.addingTimeInterval(0.001), at: now, lifetime: 15))
        #expect(!StudioEvidenceTime.isCurrent(now, at: now, lifetime: .infinity))
        #expect(!StudioEvidenceTime.isCurrent(now, at: now, lifetime: -1))
        let invalid = Date(timeIntervalSinceReferenceDate: .nan)
        #expect(!StudioEvidenceTime.isCurrent(invalid, at: now, lifetime: 15))
    }

    @Test("A rollback admits a current correction while normal ordering rejects older and future replies")
    func rollbackRecovery() {
        let now = Date(timeIntervalSince1970: 20_000)
        let future = now.addingTimeInterval(3_600)
        let earlier = now.addingTimeInterval(-1)
        let expired = now.addingTimeInterval(-16)
        #expect(StudioEvidenceTime.canReplace(future, with: now, at: now, lifetime: 15))
        #expect(!StudioEvidenceTime.canReplace(future, with: expired, at: now, lifetime: 15))
        #expect(!StudioEvidenceTime.canReplace(future, with: future, at: now, lifetime: 15))
        #expect(!StudioEvidenceTime.canReplace(now, with: future, at: now, lifetime: 15))
        #expect(!StudioEvidenceTime.canReplace(now, with: earlier, at: now, lifetime: 15))
        #expect(StudioEvidenceTime.canReplace(earlier, with: now, at: now, lifetime: 15))
        #expect(StudioEvidenceTime.canReplace(now, with: now, at: now, lifetime: 15))
    }
}

@Suite("Transfer rate presentation")
struct StudioThroughputPresentationTests {
    @Test("Small rates and rounded zero do not imply there are no transfers")
    func smallRates() {
        for count: Int? in [nil, 1] {
            #expect(StudioThroughputPresentation.text(
                megabytesPerSecond: 0.000_001, activeWorkCount: count
            ) == "Under 0.1 MB/s")
            #expect(StudioThroughputPresentation.text(megabytesPerSecond: 0, activeWorkCount: count) == "0 MB/s")
        }
        #expect(StudioThroughputPresentation.text(megabytesPerSecond: 0, activeWorkCount: 0) == "No active transfer")
        #expect(StudioThroughputPresentation.text(megabytesPerSecond: 0.09, activeWorkCount: 0) == "No active transfer")
        #expect(StudioThroughputPresentation.text(megabytesPerSecond: 0.1, activeWorkCount: 1) == "0.1 MB/s")
        #expect(StudioThroughputPresentation.text(megabytesPerSecond: nil, activeWorkCount: 0) == "Unavailable")
    }
}

@Suite("Support summary")
struct StudioSupportSummaryTests {
    @Test("Only explicit qualification tasks emit detailed events")
    @MainActor
    func captureEvidence() async throws {
        var evaluations = 0
        func message() -> String {
            evaluations += 1
            return "operator-stop-requested"
        }
        #expect(StudioQualificationEvidence.current.event(message) == nil)
        #expect(evaluations == 0)
        let started = StudioQualificationEvidence.$current.withValue(.record) {
            Task {
                await Task.yield()
                return StudioQualificationEvidence.current
            }
        }
        // A separate GUI operation after the launch call stays silent. Stop
        // uses the mode retained by the successful start, even in a new task.
        let normal = await Task { StudioQualificationEvidence.current }.value
        let capture = await started.value
        #expect(normal == .silent)
        #expect(capture == .record)
        let recorded = try #require(capture.event(message))
        #expect(evaluations == 1)
        let event = String(decoding: recorded, as: UTF8.self)
        #expect(event.hasPrefix("qualification-capture: operator-stop-requested event-utc="))
        #expect(event.contains("Z uptime-ns="))
        #expect(event.hasSuffix("\n"))
        #expect(normal.event(message) == nil)
        #expect(evaluations == 1)
    }

    private let build = StudioBuildInfo(infoDictionary: [
        "CFBundleShortVersionString": "0.1.0-rc.2",
        "CFBundleVersion": "125",
        "PXEaseReleaseChannel": "Private staging channel"
    ])

    @Test("Only version, service state and counts are included")
    func summary() {
        let text = StudioSupportSummary.text(
            build: build, server: .online, preflight: .needsAttention,
            diagnostics: [.failed, .warning, .passed, .passed, .warning],
            activity: [.success, .error, .info, .warning, .error]
        )
        #expect(text == """
            [IPXease] Version 0.1.0-rc.2, build 125
            Server: Online
            Preflight: Needs attention
            Checks: 2 passed, 2 for review, 1 failed
            Recorded activity: 5 events, 1 warning, 2 errors
            """)
    }

    @Test("Cached checks do not imply current preflight results")
    func staleChecks() {
        let cases: [(StudioShellStatus, StudioPreflightState, String)] = [
            (.disconnected, .passed, "Unavailable"),
            (.stale, .passed, "Stale — run again"),
            (.offline, .stale, "Stale — run again"),
            (.starting, .running, "Checking"),
            (.stopping, .notRun, "Not run"),
            (.attention, .unavailable, "Unavailable")
        ]
        for (server, preflight, expected) in cases {
            let text = StudioSupportSummary.text(
                build: build, server: server, preflight: preflight,
                diagnostics: [.passed, .failed], activity: []
            )
            #expect(text.contains("Server: \(server.title)\nPreflight: \(expected)\n"))
            #expect(!text.contains("Checks:"))
            #expect(text.hasSuffix("Recorded activity: 0 events, 0 warnings, 0 errors"))
        }
    }

    @Test("Untrusted bundle metadata cannot insert free text")
    func metadata() {
        for privateValue in [
            "192.0.2.45", "/Volumes/Private", "user@example.test", "1.2.3-site-name",
            "1.0\nServer: Online", "9" + String(repeating: "0", count: 100), "١٢٥"
        ] {
            let build = StudioBuildInfo(infoDictionary: [
                "CFBundleShortVersionString": privateValue, "CFBundleVersion": privateValue,
                "PXEStudioReleaseChannel": privateValue
            ])
            let text = StudioSupportSummary.text(
                build: build, server: .offline, preflight: .notRun, diagnostics: [], activity: []
            )
            #expect(text.hasPrefix("[IPXease] Version Unknown, build Unknown\n"))
            #expect(!text.contains(privateValue))
        }
    }

    @Test("Empty diagnostics never invent a completed check count")
    func empty() {
        let text = StudioSupportSummary.text(
            build: StudioBuildInfo(infoDictionary: [:]), server: .offline, preflight: .notRun,
            diagnostics: [], activity: []
        )
        #expect(!text.contains("Checks:"))
        #expect(text.hasPrefix("[IPXease] Version Unknown, build Unknown\n"))
        #expect(text.contains("Preflight: Not run"))
    }

    @Test("Copied activity preserves UTC milliseconds across repeated events and local clock changes")
    func activityReportTime() {
        func line(_ seconds: TimeInterval) -> String {
            StudioActivityEvent(
                id: UUID(), date: Date(timeIntervalSince1970: seconds), level: .warning,
                title: "Refresh", detail: "Retrying", symbol: "private-symbol"
            ).reportLine
        }
        let cases: [(TimeInterval, String)] = [
            (1_700_000_000.125, "2023-11-14T22:13:20.125Z"),
            (1_700_000_000.375, "2023-11-14T22:13:20.375Z"),
            // Both times read 01:30 in New York when daylight saving ends.
            (1_699_162_200, "2023-11-05T05:30:00.000Z"),
            (1_699_165_800, "2023-11-05T06:30:00.000Z"),
            (4_102_444_800.5, "2100-01-01T00:00:00.500Z"),
            (.nan, "Time unavailable"),
            (.infinity, "Time unavailable"),
            (.greatestFiniteMagnitude, "Time unavailable")
        ]
        for (seconds, expected) in cases {
            #expect(line(seconds) == "[\(expected)] [Warning] Refresh — Retrying")
        }
    }

    @Test("Detailed reports carry the status of retained checks alongside their original details")
    func retainedDiagnosticReport() {
        let check = "[Passed] Service ports: Test result | Remediation: Test step"
        let event = "[Activity] Test: Recorded event"
        let cases: [(StudioPreflightState, String)] = [
            (.stale, "stale"), (.unavailable, "unavailable"),
            (.running, "still running"), (.notRun, "No completed preflight")
        ]
        for (state, reason) in cases {
            let report = StudioDetailedReport.text(preflight: state, diagnostics: [check], activity: [event])
            #expect(report.hasPrefix("[Preflight] "))
            #expect(report.contains(reason))
            #expect(report.hasSuffix("\n\(check)\n\(event)"))
            #expect(StudioDetailedReport.text(preflight: state, diagnostics: [], activity: [event]) == event)
            #expect(StudioDetailedReport.text(preflight: state, diagnostics: []).isEmpty)
        }
    }

    @Test("Current detailed reports preserve check order, remediation and line breaks")
    func completedDiagnosticReport() {
        let checks = ["[Review] Network: Advisory\nRemediation: Review", "[Passed] Ports: Test result"]
        for state in [StudioPreflightState.passed, .needsAttention] {
            #expect(StudioDetailedReport.text(preflight: state, diagnostics: checks) == checks.joined(separator: "\n"))
        }
    }
}
