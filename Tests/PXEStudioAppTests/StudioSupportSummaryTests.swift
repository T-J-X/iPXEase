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

@Suite("Support summary")
struct StudioSupportSummaryTests {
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
