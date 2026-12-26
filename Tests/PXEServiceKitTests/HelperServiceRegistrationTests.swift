import Dispatch
import Foundation
import ServiceManagement
import Testing
@testable import PXEServiceKit

@Suite("Helper service registration projection")
struct HelperServiceRegistrationTests {
    @Test("a present embedded daemon makes an absent registration retryable")
    @MainActor
    func absentRegistrationProjection() {
        #expect(HelperServiceRegistration.projectedStatus(
            .notFound,
            embeddedServiceCandidateIsPresent: true
        ) == .notRegistered)
        #expect(HelperServiceRegistration.projectedStatus(
            .notFound,
            embeddedServiceCandidateIsPresent: false
        ) == .notFound)
        #expect(HelperServiceRegistration.projectedStatus(
            .requiresApproval,
            embeddedServiceCandidateIsPresent: true
        ) == .requiresApproval)
        #expect(HelperServiceRegistration.projectedStatus(
            .enabled,
            embeddedServiceCandidateIsPresent: true
        ) == .enabled)
        #expect(HelperServiceRegistration.registrationDidActivate(.enabled))
        #expect(HelperServiceRegistration.registrationDidActivate(.requiresApproval))
        #expect(!HelperServiceRegistration.registrationDidActivate(.notRegistered))
        #expect(!HelperServiceRegistration.registrationDidActivate(.notFound))
        #expect(HelperServiceRegistration.projectedStatus(
            .notFound,
            legacyStatus: .enabled,
            embeddedServiceCandidateIsPresent: true
        ) == .enabled)
        #expect(HelperServiceRegistration.projectedStatus(
            .enabled,
            legacyStatus: .notRegistered,
            embeddedServiceCandidateIsPresent: true
        ) == .notRegistered)
    }

    @Test("the package plist accepts only exact current and legacy installed helper paths", arguments: [
        "/Applications/IPXease.app/Contents/Library/LaunchServices/PXEStudioDaemon",
        "/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon",
    ])
    @MainActor
    func legacyDaemonLayoutValidation(program: String) throws {
        let fileManager = FileManager.default
        let temporaryRoot = fileManager.temporaryDirectory
            .appendingPathComponent("pxease-legacy-helper-registration-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: temporaryRoot) }

        let plistURL = temporaryRoot.appendingPathComponent("dev.pxestudio.daemon.plist")
        try fileManager.createDirectory(at: temporaryRoot, withIntermediateDirectories: true)
        try writePlist([
            "Label": "dev.pxestudio.daemon",
            "ProgramArguments": [
                program,
            ],
            "MachServices": ["dev.pxestudio.daemon": true],
        ], to: plistURL)

        #expect(HelperServiceRegistration.legacyServiceCandidateIsPresent(plistURL: plistURL))

        // The installer contract permits exactly one extra argument,
        // --runner-only, for the data-plane runner lane.
        var runnerPlist = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: plistURL),
            options: [],
            format: nil
        ) as! [String: Any]
        runnerPlist["ProgramArguments"] = [
            program,
            "--runner-only",
        ]
        try writePlist(runnerPlist, to: plistURL)
        #expect(HelperServiceRegistration.legacyServiceCandidateIsPresent(plistURL: plistURL))

        runnerPlist["ProgramArguments"] = [
            program,
            "--runner-only",
            "--unexpected",
        ]
        try writePlist(runnerPlist, to: plistURL)
        #expect(!HelperServiceRegistration.legacyServiceCandidateIsPresent(plistURL: plistURL))

        runnerPlist["ProgramArguments"] = [
            program,
            "--unexpected",
        ]
        try writePlist(runnerPlist, to: plistURL)
        #expect(!HelperServiceRegistration.legacyServiceCandidateIsPresent(plistURL: plistURL))

        var altered = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: plistURL),
            options: [],
            format: nil
        ) as! [String: Any]
        for invalidProgram in [
            "/tmp/PXEStudioDaemon",
            "/Applications/IPXease Copy.app/Contents/Library/LaunchServices/PXEStudioDaemon",
            "/Applications/IPXease.app/../IPXease.app/Contents/Library/LaunchServices/PXEStudioDaemon",
            program + ".replacement",
        ] {
            altered["ProgramArguments"] = [invalidProgram]
            try writePlist(altered, to: plistURL)
            #expect(!HelperServiceRegistration.legacyServiceCandidateIsPresent(plistURL: plistURL))
        }
    }

    @Test("launchd load probing rejects an unknown legacy job label")
    @MainActor
    func legacyLaunchDaemonLoadProbe() {
        #expect(!HelperServiceRegistration.legacyLaunchDaemonIsLoaded(
            label: "dev.pxestudio.daemon.does-not-exist-\(UUID().uuidString)"
        ))
    }

    @Test("launchd load probing has a bounded non-reentrant wait")
    @MainActor
    func legacyLaunchDaemonLoadProbeTimeout() {
        let clock = ContinuousClock()
        let start = clock.now

        let loaded = HelperServiceRegistration.legacyLaunchDaemonIsLoaded(
            launchctlURL: URL(fileURLWithPath: "/usr/bin/yes"),
            timeout: .milliseconds(50)
        )

        #expect(!loaded)
        #expect(start.duration(to: clock.now) < .seconds(1))
    }

    @Test("only the exact in-bundle launch daemon layout is retryable")
    @MainActor
    func embeddedDaemonLayoutValidation() throws {
        let fileManager = FileManager.default
        let temporaryRoot = fileManager.temporaryDirectory
            .appendingPathComponent("pxease-helper-registration-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: temporaryRoot) }

        let bundleURL = temporaryRoot.appendingPathComponent("PXEase.app", isDirectory: true)
        let launchDaemonsURL = bundleURL
            .appendingPathComponent("Contents/Library/LaunchDaemons", isDirectory: true)
        let launchServicesURL = bundleURL
            .appendingPathComponent("Contents/Library/LaunchServices", isDirectory: true)
        try fileManager.createDirectory(at: launchDaemonsURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: launchServicesURL, withIntermediateDirectories: true)

        let executableURL = launchServicesURL.appendingPathComponent("PXEStudioDaemon")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executableURL, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executableURL.path)

        let plistURL = launchDaemonsURL.appendingPathComponent("dev.pxestudio.daemon.plist")
        try writePlist(validPlist, to: plistURL)

        #expect(HelperServiceRegistration.embeddedServiceCandidateIsPresent(
            bundleURL: bundleURL,
            plistName: "dev.pxestudio.daemon.plist"
        ))

        var wrongLabel = validPlist
        wrongLabel["Label"] = "dev.example.lookalike"
        try writePlist(wrongLabel, to: plistURL)
        #expect(!HelperServiceRegistration.embeddedServiceCandidateIsPresent(
            bundleURL: bundleURL,
            plistName: "dev.pxestudio.daemon.plist"
        ))

        var escapingProgram = validPlist
        escapingProgram["BundleProgram"] = "../PXEStudioDaemon"
        try writePlist(escapingProgram, to: plistURL)
        #expect(!HelperServiceRegistration.embeddedServiceCandidateIsPresent(
            bundleURL: bundleURL,
            plistName: "dev.pxestudio.daemon.plist"
        ))

        try writePlist(validPlist, to: plistURL)
        try fileManager.removeItem(at: executableURL)
        try fileManager.createSymbolicLink(at: executableURL, withDestinationURL: URL(fileURLWithPath: "/bin/true"))
        #expect(!HelperServiceRegistration.embeddedServiceCandidateIsPresent(
            bundleURL: bundleURL,
            plistName: "dev.pxestudio.daemon.plist"
        ))
    }

    private var validPlist: [String: Any] {
        [
            "Label": "dev.pxestudio.daemon",
            "BundleProgram": "Contents/Library/LaunchServices/PXEStudioDaemon",
            "MachServices": ["dev.pxestudio.daemon": true],
        ]
    }

    private func writePlist(_ plist: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try data.write(to: url, options: .atomic)
    }
}
