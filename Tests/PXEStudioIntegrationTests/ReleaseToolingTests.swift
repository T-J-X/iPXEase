import Foundation
import Testing

@Suite("Release lifecycle tooling", .serialized)
struct ReleaseToolingTests {
    @Test("release and installer scripts are valid zsh")
    func scriptsParse() throws {
        let relativeScripts = [
            "Scripts/check.sh",
            "Scripts/verify-third-party-licenses.sh",
            "Scripts/build-app.sh",
            "Scripts/release-security.sh",
            "Scripts/installer-rendering.zsh",
            "Scripts/notarize.sh",
            "Scripts/generate-appcast.sh",
            "Scripts/build-installer.sh",
            "Scripts/build-local-helper-installer.sh",
            "Scripts/launch-latest-debug.command",
            "Scripts/launch-installed-pxease.command",
            "Scripts/notarize-installer.sh",
            "Scripts/uninstall.sh",
            "Scripts/Installer/preinstall",
            "Scripts/Installer/postinstall",
            "Scripts/LocalInstaller/postinstall",
            "Scripts/product-migration.zsh",
            "Scripts/rollback-product-rename.sh",
            "Scripts/installed-product.zsh",
            "Scripts/PXEStudio",
            "Scripts/build-product-migration-native.sh",
            "Scripts/run-phase0-evidence.sh",
            "Scripts/qualify-swift64.sh",
            "Scripts/q0-capture-process-pids.sh",
            "Scripts/run-q0-product-transaction.sh",
            "Scripts/verify-qualification-third-party-licenses.sh",
            "Scripts/run-windows-existing-server-qemu.sh",
            "Scripts/install-everything.sh",
            "Scripts/run.sh",
            "Scripts/run-unattended.sh",
            "Scripts/run-pass07-windows-attended-smb-build72.sh",
            "Scripts/run-pass07-windows-unattended-smb-build72.sh",
            "Scripts/run-pass07-windows-attended-smb-build73.sh",
            "Scripts/run-pass07-windows-unattended-smb-build73.sh",
            "Scripts/run-pass07-windows-attended-smb-build74.sh",
            "Scripts/run-pass07-windows-unattended-smb-build74.sh",
            "Scripts/run-pass07-windows-attended-smb-build75.sh",
            "Scripts/run-pass07-windows-unattended-smb-build75.sh",
            "Scripts/run-pass07-windows-attended-smb-build76.sh",
            "Scripts/run-pass07-windows-unattended-smb-build76.sh",
            "Scripts/run-pass07-windows-attended-smb-build77.sh",
            "Scripts/run-pass07-windows-unattended-smb-build77.sh",
            "Scripts/run-pass07-windows-attended-smb-build78.sh",
            "Scripts/run-pass07-windows-unattended-smb-build78.sh",
            "Scripts/run-pass07-windows-attended-smb-build79.sh",
            "Scripts/run-pass07-windows-unattended-smb-build79.sh",
            "Scripts/run-pass07-windows-attended-smb-build80.sh",
            "Scripts/run-pass07-windows-unattended-smb-build80.sh",
            "Scripts/run-pass07-windows-attended-smb-build81.sh",
            "Scripts/run-pass07-windows-unattended-smb-build81.sh",
            "Scripts/run-pass07-windows-attended-smb-build82.sh",
            "Scripts/run-pass07-windows-unattended-smb-build82.sh",
            "Scripts/run-pass07-windows-attended-smb-build84.sh",
            "Scripts/run-pass07-windows-unattended-smb-build84.sh",
            "Scripts/run-pass07-windows-attended-smb-build85.sh",
            "Scripts/run-pass07-windows-unattended-smb-build85.sh",
            "Scripts/run-pass07-windows-attended-smb-build86.sh",
            "Scripts/run-pass07-windows-unattended-smb-build86.sh",
            "Scripts/run-pass07-windows-attended-smb-build87.sh",
            "Scripts/run-pass07-windows-unattended-smb-build87.sh",
            "Scripts/run-pass07-windows-attended-smb-build88.sh",
            "Scripts/run-pass07-windows-unattended-smb-build88.sh",
            "Scripts/run-pass07-windows-attended-smb-build89.sh",
            "Scripts/run-pass07-windows-unattended-smb-build89.sh",
            "Scripts/run-pass07-windows-attended-smb-build90.sh",
            "Scripts/run-pass07-windows-unattended-smb-build90.sh",
            "Scripts/run-pass07-windows-attended-smb-build91.sh",
            "Scripts/run-pass07-windows-unattended-smb-build91.sh",
            "Scripts/run-pass07-windows-diagnostic-smb-build92.sh",
            "Scripts/run-pass07-windows-attended-smb-build92.sh",
            "Scripts/run-pass07-windows-unattended-smb-build92.sh",
            "Scripts/run-pass07-windows-diagnostic-smb-build93.sh",
            "Scripts/run-pass07-windows-attended-smb-build93.sh",
            "Scripts/run-pass07-windows-unattended-smb-build93.sh",
            "Scripts/run-pass07-windows-diagnostic-smb-build94.sh",
            "Scripts/run-pass07-windows-attended-smb-build94.sh",
            "Scripts/run-pass07-windows-unattended-smb-build94.sh",
            "Scripts/run-pass07-windows-diagnostic-smb-build95.sh",
            "Scripts/run-pass07-windows-attended-smb-build95.sh",
            "Scripts/run-pass07-windows-unattended-smb-build95.sh",
            "Scripts/run-pass10-windows-attended-smb-build115.sh",
            "Scripts/run-pass10-windows-unattended-smb-build115.sh",
            "Scripts/run-pass10-windows-attended-smb-build116.sh",
            "Scripts/run-pass10-windows-unattended-smb-build116.sh",
        ]
        let stagingRoot = try temporaryDirectory(named: "release-scripts-parse")
        defer { try? FileManager.default.removeItem(at: stagingRoot) }
        for relativePath in relativeScripts {
            let source = repositoryRoot.appendingPathComponent(relativePath)
            let staged = stagingRoot.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(
                at: staged.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            // Avoid clonefileat: the Xcode-hosted test sandbox can block the
            // copy-on-write fast path even when ordinary file I/O is allowed.
            try Data(contentsOf: source).write(to: staged, options: .atomic)
            // zsh treats arguments after the first script as its positional
            // parameters. Each installer and launcher needs its own parse.
            let result = try run(
                executable: URL(fileURLWithPath: "/bin/zsh"),
                arguments: ["-fn", staged.path],
                environment: [:],
                timeout: 10
            )
            #expect(result.status == 0, Comment(rawValue: "\(relativePath): \(result.output)"))
        }
    }

    @Test("XcodeGen keeps the distributed notification exception on the UI test runner only")
    func uiTestEntitlementsContract() throws {
        let project = try scriptSource("project.yml")
        let path = "Resources/Tests/PXEStudioUITests.entitlements"
        let target = try #require(project.range(of: "\n  PXEStudioUITests:\n"))
        let settings = project[target.upperBound...].split(separator: "\n").prefix {
            $0.hasPrefix("    ")
        }
        #expect(settings.contains { $0.trimmingCharacters(in: .whitespaces) == "CODE_SIGN_ENTITLEMENTS: \(path)" })
        #expect(project.components(separatedBy: path).count == 2)

        let data = try Data(contentsOf: repositoryRoot.appendingPathComponent(path))
        let values = try PropertyListDecoder().decode([String: [String]].self, from: data)
        #expect(values == [
            "com.apple.security.temporary-exception.sbpl": ["(allow distributed-notification-post)"]
        ])
    }

    @Test("private library exceptions and test permissions stay out of distribution entitlements")
    func productionEntitlementsContract() throws {
        func read(_ path: String) throws -> [String: Any] {
            let data = try Data(contentsOf: repositoryRoot.appendingPathComponent("Resources/" + path))
            let decoded = try PropertyListSerialization.propertyList(from: data, format: nil)
            return try #require(decoded as? [String: Any])
        }

        let disableValidation = "com.apple.security.cs.disable-library-validation"
        let lookup = "com.apple.security.temporary-exception.mach-lookup.global-name"
        let app = try read("App/PXEStudio.entitlements")
        let allowed: Set<String> = [
            "com.apple.security.app-sandbox",
            "com.apple.security.files.user-selected.read-only",
            "com.apple.security.network.client",
            "com.apple.security.network.server",
            lookup,
        ]
        #expect(Set(app.keys).isSubset(of: allowed))
        #expect(app[lookup] as? [String] == ["dev.pxestudio.daemon"])

        var localApp = try read("App/PXEStudioLocalAdHoc.entitlements")
        let privateException = localApp.removeValue(forKey: disableValidation) as? Bool
        #expect(privateException == true)
        #expect(NSDictionary(dictionary: app).isEqual(to: localApp))

        let daemon = try read("Helper/PXEStudioDaemon.entitlements")
        #expect(daemon as? [String: Bool] == [disableValidation: false])
        let local = try read("Helper/PXEStudioDaemonLocalAdHoc.entitlements")
        #expect(local as? [String: Bool] == [disableValidation: true])
        let modelRunner = try read("Helper/PXELocalModelRunnerLocalAdHoc.entitlements")
        #expect(modelRunner as? [String: Bool] == [disableValidation: true])

        let project = try scriptSource("project.yml")
        let distribution = try scriptSource("Scripts/build-app.sh")
        for path in ["Resources/App/PXEStudio.entitlements", "Resources/Helper/PXEStudioDaemon.entitlements"] {
            #expect(project.contains("CODE_SIGN_ENTITLEMENTS: " + path))
            #expect(distribution.contains("--entitlements \"$project_root/" + path + "\""))
        }
        #expect(!project.contains("LocalAdHoc.entitlements"))
        #expect(!distribution.contains("LocalAdHoc.entitlements"))
    }

    @Test("qualification-only TPM notices remain separate and hash bound")
    func qualificationTPMNoticesContract() throws {
        let manifest = try scriptSource("Resources/Qualification/ThirdParty/manifest.json")
        let verifier = repositoryRoot.appendingPathComponent(
            "Scripts/verify-qualification-third-party-licenses.sh"
        )
        let qualificationRoot = repositoryRoot.appendingPathComponent(
            "Resources/Qualification/ThirdParty"
        )
        let result = try run(
            executable: URL(fileURLWithPath: "/bin/zsh"),
            arguments: [verifier.path, qualificationRoot.path],
            environment: [:]
        )

        #expect(result.status == 0, Comment(rawValue: result.output))
        #expect(manifest.contains(#""scope": "qualification-host-only""#))
        #expect(manifest.contains(#""distributedWithPXEase": false"#))
        #expect(manifest.contains("538a2dbbadcf907fb3910aa69e11b7c80d333950731809ade67129eda80c9a7a"))
    }

    @Test("Swift 6.4 qualification isolates Xcode beta 6 test hosts")
    func swift64QualificationDiagnosticsContract() throws {
        let source = try scriptSource("Scripts/qualify-swift64.sh")
        let testInvocationStart = try #require(
            source.range(of: #"capture "$evidence_dir/test-without-building.log""#)?.lowerBound
        )
        let testInvocationEnd = try #require(
            source.range(of: "test_exit=$?", range: testInvocationStart ..< source.endIndex)?.upperBound
        )
        let testInvocation = source[testInvocationStart ..< testInvocationEnd]

        #expect(source.contains("/usr/sbin/DevToolsSecurity -status"))
        #expect(source.contains("status --porcelain=v1 --untracked-files=normal"))
        #expect(source.contains("/private/tmp/pxe-swift64-qualification.XXXXXX"))
        #expect(source.contains("git clone --no-hardlinks --quiet"))
        #expect(source.contains(#"gemma_payload_relative="Resources/App/ThirdParty/gemma-classifier""#))
        #expect(source.contains("ditto --norsrc --noextattr --noqtn --noacl --clone"))
        #expect(source.contains("write_regular_file_manifest"))
        #expect(source.contains("source-and-staged-manifests=identical"))
        #expect(source.contains(#"derived_data="$qualification_stage_root/DerivedData""#))
        #expect(source.contains(#"retain_result_bundle_if_present "$test_result_staged" "$test_result""#))
        #expect(!source.contains(#"derived_data="$evidence_dir/DerivedData""#))
        #expect(testInvocation.contains("-project \"$qualification_project_root/PXEStudio.xcodeproj\""))
        #expect(source.contains("-only-testing:IPXeaseLocalTestSupervisorTests"))
        #expect(source.contains("Tests/IPXeaseLocalTestSupervisorTests"))
        #expect(testInvocation.contains(#""${targets_to_test[@]}""#))
        #expect(testInvocation.contains("-collect-test-diagnostics never"))
        #expect(testInvocation.contains("-resultBundlePath \"$test_result_staged\""))
        #expect(testInvocation.contains("-parallel-testing-enabled NO"))
    }

    @Test("phase-0 capture lifecycle is fail-closed to owned tcpdump processes")
    func phase0CaptureOwnershipContract() throws {
        let source = try scriptSource("Scripts/run-phase0-evidence.sh")

        #expect(source.contains("capture_process_matches"))
        #expect(source.contains("capture-stop-refused-unowned-pid"))
        #expect(source.contains("capture-start-refused-unowned-pid"))
        #expect(source.contains("owned-process-verified: $process_was_owned"))
        #expect(source.contains("-w $pcap_file"))
        #expect(source.contains("-i $phase0_interface"))
        #expect(source.contains("resolved_source_head"))
        #expect(source.contains("SOURCE_IDENTITY"))
    }

    @Test("installed app retains self-contained Build 95, Build 115, and Build 116 qualification tooling")
    func installedQualificationBundleContract() throws {
        let project = try scriptSource("project.yml")
        let readme = try scriptSource("Resources/App/QualificationBundle/README.md")

        for requiredPath in [
            "run-pass07-windows-diagnostic-smb-build95.sh",
            "run-pass07-windows-attended-smb-build95.sh",
            "run-pass07-windows-unattended-smb-build95.sh",
            "run-pass10-windows-attended-smb-build115.sh",
            "run-pass10-windows-unattended-smb-build115.sh",
            "run-pass10-windows-attended-smb-build116.sh",
            "run-pass10-windows-unattended-smb-build116.sh",
            "run-q0-product-transaction.sh",
            "run-phase0-evidence.sh",
            "cleanup-stale-q0-transactions.sh",
            "q0-capture-process-pids.sh",
            "validate-runtime-manifest.swift",
            "MiniTFTPPayloadManifest.swift",
            "MiniTFTP.swift",
            "InProcessStudioService.swift",
        ] {
            #expect(project.contains(requiredPath))
        }
        #expect(project.contains("Resources/QualificationBundle"))
        #expect(project.contains("SOURCE_IDENTITY"))
        #expect(project.contains("SHA256SUMS"))
        #expect(readme.contains("Build 116 carries that same qualification bundle"))
        #expect(readme.contains("do not execute or source a Build 95 launcher"))
        let localInstaller = try scriptSource("Scripts/build-local-helper-installer.sh")
        #expect(localInstaller.contains("QualificationBundle"))
        #expect(localInstaller.contains("shasum -a 256 --check SHA256SUMS"))
        #expect(localInstaller.contains("bundled qualification source commit"))
    }

    @Test("Slice J product transaction launcher is parameterized and fail-closed")
    func q0ProductTransactionContract() throws {
        let source = try scriptSource("Scripts/run-q0-product-transaction.sh")

        #expect(source.contains("--interface"))
        #expect(source.contains("--firmware <seabios|uefi>"))
        #expect(source.contains("--profile <uuid>"))
        #expect(source.contains("--boot-transient"))
        #expect(source.contains("--require-guest-exit"))
        #expect(source.contains("--mac"))
        #expect(source.contains("--root"))
        #expect(source.contains("qualification-authority: PASS_03_Q0_SEABIOS_PRODUCT_TRANSACTION.md:45-51"))
        #expect(source.contains("S20 NIC_OPTION_ROM_PERMITTED branch selected"))
        #expect(source.contains("/boot/menu.ipxe"))
        #expect(source.contains("menu_contains_boot_entry"))
        #expect(source.contains("$2 != \"--gap\" && $2 != \"local\""))
        #expect(source.contains("$1 == \"chain\""))
        #expect(source.contains("(profile|image)"))
        #expect(source.contains("cleanup-status:"))
        #expect(source.contains("vmnet-bridged"))
        #expect(source.contains("kill -INT"))
        #expect(source.contains("kill -KILL"))
        #expect(source.contains("launchctl asuser"))
        #expect(source.contains("capture-console-user"))
        #expect(source.contains("capture-launcher-pid"))
        #expect(source.contains("launcher-stderr"))
        #expect(source.contains("capture-profile-id"))
        #expect(source.contains("TRANSIENT_NETWORK_FIRST_THEN_LOCAL_DISK"))
        #expect(source.contains("-boot once=n"))
        #expect(source.contains("attended install disk retains a device bootindex"))
        #expect(source.contains(#"disk_device_arg="virtio-blk-pci,drive=install""#))
        #expect(!source.contains("virtio-blk-pci,drive=install,bootindex=1"))
        #expect(source.contains(#"guest_cpu_model="max""#))
        #expect(source.contains(#"install_disk_controller="nvme""#))
        #expect(source.contains(#"disk_device_arg="nvme,drive=install,serial=$disk_serial""#))
        #expect(source.contains(#"name for name in ("sse4.2", "popcnt")"#))
        #expect(!source.contains(#"if (( boot_transient )) || [[ "$firmware" == uefi ]]"#))
        #expect(source.contains("transient transaction mixes -boot once=n with a device bootindex"))
        #expect(source.contains(#"elif firmware == "uefi":"#))
        #expect(source.contains("screenshot_count = max("))
        #expect(!source.contains("for _ in range(60):"))
        #expect(source.contains("qemu_wait_elapsed"))
        #expect(!source.contains(#"sleep "$timeout_seconds""#))
        #expect(source.contains("udp_listener_ready"))
        #expect(source.contains("attempt <= 3"))
        #expect(source.contains("/usr/sbin/netstat"))
        #expect(source.contains("capture_dnsmasq_pid_for_readiness"))
        #expect(source.contains("orphan-scan"))
        #expect(source.contains("exact orphaned helper survived bounded cleanup"))
        #expect(source.contains("/usr/bin/sudo -n -u"))
        #expect(source.contains("-PXEaseQualificationCapture"))
        #expect(source.contains("stabilization=$capture_startup_stabilization_seconds"))
        #expect(source.contains("startup-stabilization-complete seconds=$capture_startup_stabilization_seconds"))
        #expect(source.contains("capture startup stabilization must be 10..300 seconds"))
        #expect(try scriptSource("Scripts/run-pass07-windows-attended-smb-build72.sh").contains("--server-stabilization 240"))
        #expect(try scriptSource("Scripts/run-pass07-windows-unattended-smb-build72.sh").contains("--server-stabilization 240"))
        let build73Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build73.sh")
        let build73Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build73.sh")
        let build74Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build74.sh")
        let build74Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build74.sh")
        let build75Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build75.sh")
        let build75Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build75.sh")
        let build76Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build76.sh")
        let build76Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build76.sh")
        let build77Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build77.sh")
        let build77Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build77.sh")
        let build78Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build78.sh")
        let build78Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build78.sh")
        let build79Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build79.sh")
        let build79Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build79.sh")
        let build80Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build80.sh")
        let build80Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build80.sh")
        let build81Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build81.sh")
        let build81Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build81.sh")
        let build82Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build82.sh")
        let build82Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build82.sh")
        let build84Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build84.sh")
        let build84Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build84.sh")
        let build85Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build85.sh")
        let build85Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build85.sh")
        let build86Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build86.sh")
        let build86Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build86.sh")
        let build87Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build87.sh")
        let build87Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build87.sh")
        let build88Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build88.sh")
        let build88Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build88.sh")
        let build89Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build89.sh")
        let build89Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build89.sh")
        let build90Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build90.sh")
        let build90Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build90.sh")
        let build91Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build91.sh")
        let build91Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build91.sh")
        let build92Diagnostic = try scriptSource("Scripts/run-pass07-windows-diagnostic-smb-build92.sh")
        let build92Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build92.sh")
        let build92Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build92.sh")
        let build93Diagnostic = try scriptSource("Scripts/run-pass07-windows-diagnostic-smb-build93.sh")
        let build93Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build93.sh")
        let build93Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build93.sh")
        let build94Diagnostic = try scriptSource("Scripts/run-pass07-windows-diagnostic-smb-build94.sh")
        let build94Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build94.sh")
        let build94Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build94.sh")
        let build95Diagnostic = try scriptSource("Scripts/run-pass07-windows-diagnostic-smb-build95.sh")
        let build95Attended = try scriptSource("Scripts/run-pass07-windows-attended-smb-build95.sh")
        let build95Unattended = try scriptSource("Scripts/run-pass07-windows-unattended-smb-build95.sh")
        let build115Attended = try scriptSource("Scripts/run-pass10-windows-attended-smb-build115.sh")
        let build115Unattended = try scriptSource("Scripts/run-pass10-windows-unattended-smb-build115.sh")
        let build116Attended = try scriptSource("Scripts/run-pass10-windows-attended-smb-build116.sh")
        let build116Unattended = try scriptSource("Scripts/run-pass10-windows-unattended-smb-build116.sh")
        let wholePackageInstaller = try scriptSource("Scripts/install-everything.sh")
        let convenienceRunner = try scriptSource("Scripts/run.sh")
        let unattendedConvenienceRunner = try scriptSource("Scripts/run-unattended.sh")
        #expect(build73Attended.contains("--capture-startup-stabilization 90"))
        #expect(build73Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build73Attended.contains("--server-stabilization 240"))
        #expect(build73Unattended.contains("--server-stabilization 240"))
        #expect(build74Attended.contains("--capture-startup-stabilization 90"))
        #expect(build74Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build74Attended.contains("--server-stabilization 240"))
        #expect(build74Unattended.contains("--server-stabilization 240"))
        #expect(build74Attended.contains("expected 74"))
        #expect(build74Unattended.contains("expected 74"))
        #expect(build75Attended.contains("--capture-startup-stabilization 90"))
        #expect(build75Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build75Attended.contains("--server-stabilization 240"))
        #expect(build75Unattended.contains("--server-stabilization 240"))
        #expect(build75Attended.contains("expected 75"))
        #expect(build75Unattended.contains("expected 75"))
        #expect(build76Attended.contains("--capture-startup-stabilization 90"))
        #expect(build76Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build76Attended.contains("--server-stabilization 240"))
        #expect(build76Unattended.contains("--server-stabilization 240"))
        #expect(build76Attended.contains("expected 76"))
        #expect(build76Unattended.contains("expected 76"))
        #expect(build76Attended.contains("--restart-helper-before-launch"))
        #expect(build76Unattended.contains("--restart-helper-before-launch"))
        #expect(build77Attended.contains("--capture-startup-stabilization 90"))
        #expect(build77Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build77Attended.contains("--server-stabilization 240"))
        #expect(build77Unattended.contains("--server-stabilization 240"))
        #expect(build77Attended.contains("expected 77"))
        #expect(build77Unattended.contains("expected 77"))
        #expect(build77Attended.contains("--restart-helper-before-launch"))
        #expect(build77Unattended.contains("--restart-helper-before-launch"))
        #expect(build78Attended.contains("--capture-startup-stabilization 90"))
        #expect(build78Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build78Attended.contains("--server-stabilization 240"))
        #expect(build78Unattended.contains("--server-stabilization 240"))
        #expect(build78Attended.contains("expected 78"))
        #expect(build78Unattended.contains("expected 78"))
        #expect(build78Attended.contains("--restart-helper-before-launch"))
        #expect(build78Unattended.contains("--restart-helper-before-launch"))
        #expect(build79Attended.contains("--capture-startup-stabilization 90"))
        #expect(build79Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build79Attended.contains("--server-stabilization 240"))
        #expect(build79Unattended.contains("--server-stabilization 240"))
        #expect(build79Attended.contains("expected 79"))
        #expect(build79Unattended.contains("expected 79"))
        #expect(build79Attended.contains("--restart-helper-before-launch"))
        #expect(build79Unattended.contains("--restart-helper-before-launch"))
        #expect(build80Attended.contains("--capture-startup-stabilization 90"))
        #expect(build80Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build80Attended.contains("--server-stabilization 240"))
        #expect(build80Unattended.contains("--server-stabilization 240"))
        #expect(build80Attended.contains("expected 80"))
        #expect(build80Unattended.contains("expected 80"))
        #expect(build80Attended.contains("--restart-helper-before-launch"))
        #expect(build80Unattended.contains("--restart-helper-before-launch"))
        #expect(build81Attended.contains("--capture-startup-stabilization 90"))
        #expect(build81Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build81Attended.contains("--server-stabilization 240"))
        #expect(build81Unattended.contains("--server-stabilization 240"))
        #expect(build81Attended.contains("expected 81"))
        #expect(build81Unattended.contains("expected 81"))
        #expect(build81Attended.contains("--restart-helper-before-launch"))
        #expect(build81Unattended.contains("--restart-helper-before-launch"))
        #expect(build82Attended.contains("--capture-startup-stabilization 90"))
        #expect(build82Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build82Attended.contains("--server-stabilization 240"))
        #expect(build82Unattended.contains("--server-stabilization 240"))
        #expect(build82Attended.contains("expected 82"))
        #expect(build82Unattended.contains("expected 82"))
        #expect(build82Attended.contains("--restart-helper-before-launch"))
        #expect(build82Unattended.contains("--restart-helper-before-launch"))
        #expect(build82Attended.contains("3967a402d38e22a3bab4548a8129f7eb09ee3651470f3db6fe51f34489426a81"))
        #expect(build82Unattended.contains("3967a402d38e22a3bab4548a8129f7eb09ee3651470f3db6fe51f34489426a81"))
        #expect(build84Attended.contains("--capture-startup-stabilization 90"))
        #expect(build84Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build84Attended.contains("--server-stabilization 240"))
        #expect(build84Unattended.contains("--server-stabilization 240"))
        #expect(build84Attended.contains("expected 84"))
        #expect(build84Unattended.contains("expected 84"))
        #expect(build84Attended.contains("--restart-helper-before-launch"))
        #expect(build84Unattended.contains("--restart-helper-before-launch"))
        #expect(build84Attended.contains("946cb9bab5a8912d3ff8ea086009d6ea52df24d16f3fb7fbc12912aeb6fefd7c"))
        #expect(build84Unattended.contains("946cb9bab5a8912d3ff8ea086009d6ea52df24d16f3fb7fbc12912aeb6fefd7c"))
        #expect(build84Attended.contains("5de1b03e6c6639bffe9422977106e1f0560d30f065992a4ccd238dedf17e7d5c"))
        #expect(build84Unattended.contains("5de1b03e6c6639bffe9422977106e1f0560d30f065992a4ccd238dedf17e7d5c"))
        #expect(build85Attended.contains("--capture-startup-stabilization 90"))
        #expect(build85Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build85Attended.contains("--server-stabilization 240"))
        #expect(build85Unattended.contains("--server-stabilization 240"))
        #expect(build85Attended.contains("expected 85"))
        #expect(build85Unattended.contains("expected 85"))
        #expect(build85Attended.contains("--restart-helper-before-launch"))
        #expect(build85Unattended.contains("--restart-helper-before-launch"))
        #expect(build85Attended.contains("8e2a312e6b6439a4c60b1fc959b910824ab29e5b14049bc09c4ea659baee666a"))
        #expect(build85Unattended.contains("8e2a312e6b6439a4c60b1fc959b910824ab29e5b14049bc09c4ea659baee666a"))
        #expect(build85Attended.contains("5de1b03e6c6639bffe9422977106e1f0560d30f065992a4ccd238dedf17e7d5c"))
        #expect(build85Unattended.contains("5de1b03e6c6639bffe9422977106e1f0560d30f065992a4ccd238dedf17e7d5c"))
        #expect(build86Attended.contains("--capture-startup-stabilization 90"))
        #expect(build86Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build86Attended.contains("--server-stabilization 240"))
        #expect(build86Unattended.contains("--server-stabilization 240"))
        #expect(build86Attended.contains("expected 86"))
        #expect(build86Unattended.contains("expected 86"))
        #expect(build86Attended.contains("--restart-helper-before-launch"))
        #expect(build86Unattended.contains("--restart-helper-before-launch"))
        #expect(build86Attended.contains("c10b08fcc44950dcdbc4574d346464ab7b4d78d86a5e1cde47068ad6a01cdf24"))
        #expect(build86Unattended.contains("c10b08fcc44950dcdbc4574d346464ab7b4d78d86a5e1cde47068ad6a01cdf24"))
        #expect(build86Attended.contains("a2a1538251a818209a196ba82a3ea02b8aa4871a9a6ee9df5fb77b8abc67b9ed"))
        #expect(build86Unattended.contains("a2a1538251a818209a196ba82a3ea02b8aa4871a9a6ee9df5fb77b8abc67b9ed"))
        #expect(build87Attended.contains("--capture-startup-stabilization 90"))
        #expect(build87Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build87Attended.contains("--server-stabilization 240"))
        #expect(build87Unattended.contains("--server-stabilization 240"))
        #expect(build87Attended.contains("expected 87"))
        #expect(build87Unattended.contains("expected 87"))
        #expect(build87Attended.contains("--restart-helper-before-launch"))
        #expect(build87Unattended.contains("--restart-helper-before-launch"))
        #expect(build87Attended.contains("4b16494f7c49ec4d3f8e52b950c8cee3e1fcfa056d7928a22795444771437793"))
        #expect(build87Unattended.contains("4b16494f7c49ec4d3f8e52b950c8cee3e1fcfa056d7928a22795444771437793"))
        #expect(build87Attended.contains("e3e42da3ae85fe7c9093632faf9eb8bab00d1210fe537f89144981a4e5e85db0"))
        #expect(build87Unattended.contains("e3e42da3ae85fe7c9093632faf9eb8bab00d1210fe537f89144981a4e5e85db0"))
        #expect(build88Attended.contains("--capture-startup-stabilization 90"))
        #expect(build88Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build88Attended.contains("--server-stabilization 240"))
        #expect(build88Unattended.contains("--server-stabilization 240"))
        #expect(build88Attended.contains("expected 88"))
        #expect(build88Unattended.contains("expected 88"))
        #expect(build88Attended.contains("--restart-helper-before-launch"))
        #expect(build88Unattended.contains("--restart-helper-before-launch"))
        #expect(build88Attended.contains("3d3f771c5a47f68b77d0f6e574cafeb02ba01af6feabf0433af8694dce477d49"))
        #expect(build88Unattended.contains("3d3f771c5a47f68b77d0f6e574cafeb02ba01af6feabf0433af8694dce477d49"))
        #expect(build88Attended.contains("00b924fb5e883ae24dac36dbec4b0a936c81ff590feffb65e166f6d9281afa09"))
        #expect(build88Unattended.contains("00b924fb5e883ae24dac36dbec4b0a936c81ff590feffb65e166f6d9281afa09"))
        #expect(build89Attended.contains("--capture-startup-stabilization 90"))
        #expect(build89Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build89Attended.contains("--server-stabilization 240"))
        #expect(build89Unattended.contains("--server-stabilization 240"))
        #expect(build89Attended.contains("--memory 20480 --smp 4 --disk 102400"))
        #expect(build89Unattended.contains("--memory 20480 --smp 4 --disk 102400"))
        #expect(!build89Attended.contains("--disk 61440"))
        #expect(!build89Unattended.contains("--disk 61440"))
        #expect(build89Attended.contains("expected 89"))
        #expect(build89Unattended.contains("expected 89"))
        #expect(build89Attended.contains("--restart-helper-before-launch"))
        #expect(build89Unattended.contains("--restart-helper-before-launch"))
        #expect(build89Attended.contains("2fe4a97c1fb814bb9bbb9a18ad6f540937d2ad356a0b2a7726333d4a3fb6fa12"))
        #expect(build89Unattended.contains("2fe4a97c1fb814bb9bbb9a18ad6f540937d2ad356a0b2a7726333d4a3fb6fa12"))
        #expect(build89Attended.contains("2684ddce0130b2ed033f601f60247ed0e13e737e0a63c0be22713fd936f3d449"))
        #expect(build89Unattended.contains("2684ddce0130b2ed033f601f60247ed0e13e737e0a63c0be22713fd936f3d449"))
        #expect(build90Attended.contains("--capture-startup-stabilization 90"))
        #expect(build90Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build90Attended.contains("--server-stabilization 240"))
        #expect(build90Unattended.contains("--server-stabilization 240"))
        #expect(build90Attended.contains("--memory 20480 --smp 4 --disk 102400"))
        #expect(build90Unattended.contains("--memory 20480 --smp 4 --disk 102400"))
        #expect(build90Attended.contains("expected 90"))
        #expect(build90Unattended.contains("expected 90"))
        #expect(build90Attended.contains("--restart-helper-before-launch"))
        #expect(build90Unattended.contains("--restart-helper-before-launch"))
        #expect(build90Attended.contains("--swtpm /opt/homebrew/bin/swtpm"))
        #expect(build90Unattended.contains("--swtpm /opt/homebrew/bin/swtpm"))
        #expect(build90Attended.contains("6bf05caca00814fa75a2dbcc7b951286a494be3bdd6b2fa2f95eb17cdb1cbbb8"))
        #expect(build90Unattended.contains("6bf05caca00814fa75a2dbcc7b951286a494be3bdd6b2fa2f95eb17cdb1cbbb8"))
        #expect(build90Attended.contains("f2e4cf332dd2963a03e524ed27196c03edead2fa17169665aa3a9feb172f5057"))
        #expect(build90Unattended.contains("f2e4cf332dd2963a03e524ed27196c03edead2fa17169665aa3a9feb172f5057"))
        #expect(build91Attended.contains("--capture-startup-stabilization 90"))
        #expect(build91Unattended.contains("--capture-startup-stabilization 90"))
        #expect(build91Attended.contains("--server-stabilization 240"))
        #expect(build91Unattended.contains("--server-stabilization 240"))
        #expect(build91Attended.contains("--memory 20480 --smp 4 --disk 102400"))
        #expect(build91Unattended.contains("--memory 20480 --smp 4 --disk 102400"))
        #expect(build91Attended.contains("expected 91"))
        #expect(build91Unattended.contains("expected 91"))
        #expect(build91Attended.contains("--restart-helper-before-launch"))
        #expect(build91Unattended.contains("--restart-helper-before-launch"))
        #expect(build91Attended.contains("--swtpm /opt/homebrew/bin/swtpm"))
        #expect(build91Unattended.contains("--swtpm /opt/homebrew/bin/swtpm"))
        #expect(build91Attended.contains("cbd332cafcaa187b72779a993ba2314c7feef73e625cac79bf34c404d2af2079"))
        #expect(build91Unattended.contains("cbd332cafcaa187b72779a993ba2314c7feef73e625cac79bf34c404d2af2079"))
        #expect(build91Attended.contains("a419d98625d285889ea33af25839104a00685e7bd41c97721a9925e705433a29"))
        #expect(build91Unattended.contains("a419d98625d285889ea33af25839104a00685e7bd41c97721a9925e705433a29"))
        for build92 in [build92Diagnostic, build92Attended, build92Unattended] {
            #expect(build92.contains("--capture-startup-stabilization 90"))
            #expect(build92.contains("--server-stabilization 240"))
            #expect(build92.contains("--memory 20480 --smp 4 --disk 102400"))
            #expect(build92.contains("expected 92"))
            #expect(build92.contains("--restart-helper-before-launch"))
            #expect(build92.contains("--swtpm /opt/homebrew/bin/swtpm"))
            #expect(build92.contains("5c825941ba747ac0d53805f560e4463ceab43035b06d33cff051a7a910519253"))
            #expect(build92.contains("235db84e8a176e98dd9a422a5619e66edd9e8b1dcd15dec32643ab84e5ac4289"))
            #expect(build92.contains("4de91aca73551b1f319aa09a8035e004a9646122eba55c40390812de3590afaf"))
        }
        #expect(build92Diagnostic.contains("controlled-diagnostic-smb-build92"))
        #expect(build92Attended.contains("C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"))
        #expect(build92Unattended.contains("B0094EF6-69D2-4752-9A4B-FA7384A942F9"))
        for build93 in [build93Diagnostic, build93Attended, build93Unattended] {
            #expect(build93.contains("--capture-startup-stabilization 90"))
            #expect(build93.contains("--server-stabilization 240"))
            #expect(build93.contains("--memory 20480 --smp 4 --disk 102400"))
            #expect(build93.contains("expected 93"))
            #expect(build93.contains("--restart-helper-before-launch"))
            #expect(build93.contains("--swtpm /opt/homebrew/bin/swtpm"))
            #expect(build93.contains("44655ce35e2569becc3e115d159e5dc44b3a22b0f39add61d4663f6b3de30516"))
            #expect(build93.contains("3264662ebf24b6e4d6e38380d7b304fb0425b5615caf4db66079520a2db8af8b"))
            #expect(build93.contains("88b6b7a8e2eb9e727a3b8cec886536305ab38101ba92e5f5ec95fe614e96acef"))
            #expect(build93.contains("5f36416799194a024fc4866e729d1434d1c504c2d957878fba8210b2d7e04caa"))
        }
        #expect(build93Diagnostic.contains("controlled-diagnostic-smb-build93"))
        #expect(build93Attended.contains("C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"))
        #expect(build93Unattended.contains("B0094EF6-69D2-4752-9A4B-FA7384A942F9"))
        for build94 in [build94Diagnostic, build94Attended, build94Unattended] {
            #expect(build94.contains("--capture-startup-stabilization 90"))
            #expect(build94.contains("--server-stabilization 240"))
            #expect(build94.contains("--memory 20480 --smp 4 --disk 102400"))
            #expect(build94.contains("expected 94"))
            #expect(build94.contains("--restart-helper-before-launch"))
            #expect(build94.contains("--swtpm /opt/homebrew/bin/swtpm"))
            #expect(build94.contains("47a32d9ebcd5adec2ac3e746b3ba3b112a0bb5fa6cedf17460e0c7c5d720f23e"))
            #expect(build94.contains("adca48e490abb24976b2aedb2b457199be76ab96408cfa2aa8fe9b7fa19b1852"))
            #expect(build94.contains("75d94189540eedf6adf37ca4158e77529ff09b392ec65069d73eecf79dca4a06"))
            #expect(build94.contains("38059516712240ab3d7542f84ad6702c4b0883ad77268f25ff41de49a04ded43"))
        }
        #expect(build94Diagnostic.contains("controlled-diagnostic-smb-build94"))
        #expect(build94Diagnostic.contains("Setup discovers the local media binding"))
        #expect(build94Attended.contains("C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"))
        #expect(build94Unattended.contains("B0094EF6-69D2-4752-9A4B-FA7384A942F9"))
        for build95 in [build95Diagnostic, build95Attended, build95Unattended] {
            #expect(build95.contains("--capture-startup-stabilization 90"))
            #expect(build95.contains("--server-stabilization 240"))
            #expect(build95.contains("--memory 20480 --smp 4 --disk 102400"))
            #expect(build95.contains("expected 95"))
            #expect(build95.contains("--restart-helper-before-launch"))
            #expect(build95.contains("--swtpm /opt/homebrew/bin/swtpm"))
            #expect(build95.contains("5aab1eaa077d5a6d81795b25d440ebb520bc40a4118abcafa14a44310595a0a8"))
            #expect(build95.contains("f8bd76e65e60932bf40daf190e193ae592a0ac4aeb03cbf1e14cce4490303f27"))
            #expect(build95.contains("aadb5fb66ad900a815741ced67a99ec18043be0a3a16d8695992f80a63e2ad7e"))
            #expect(build95.contains("7c4131a63260ffa33bad86c621e8735cec0068887deb49e2a6221df7968f4d1c"))
        }
        #expect(build95Diagnostic.contains("controlled-diagnostic-smb-build95"))
        #expect(build95Diagnostic.contains("canonical ISO"))
        #expect(build95Attended.contains("C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"))
        #expect(build95Unattended.contains("C3C96D96-E455-43FD-B45C-B6351AD553FD"))
        #expect(!build95Unattended.contains("B0094EF6-69D2-4752-9A4B-FA7384A942F9"))
        #expect(build95Unattended.contains("UNATTENDED_SMB"))
        #expect(build95Unattended.contains("B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B"))
        #expect(build95Unattended.contains("automation/windows/unattend-qualification.xml"))
        #expect(build95Unattended.contains("8a340963d929f8422546b71d537b8948cb488a7cec2cad68fae3ff7a239d4d36"))
        #expect(build95Unattended.contains("63461968272636030457a18d519b689372d65134aeeb504d28229b1183a43b7a"))
        #expect(build95Unattended.contains("sqlite3 -readonly -batch"))
        for build115 in [build115Attended, build115Unattended] {
            #expect(build115.contains("--capture-startup-stabilization 90"))
            #expect(build115.contains("--server-stabilization 240"))
            #expect(build115.contains("--memory 20480 --smp 4 --disk 102400"))
            #expect(build115.contains(#"qualification_build="${PXE_PASS10_BUILD:-115}""#))
            #expect(build115.contains("--restart-helper-before-launch"))
            #expect(build115.contains("--swtpm /opt/homebrew/bin/swtpm"))
            #expect(build115.contains("4f4f0b2232a695045086c7817c804f8772f330e31dcaea57ebcd0a316b322272"))
            #expect(build115.contains("2c8e071d98a9df8da798717d2c45fe0881c84b6882b2f72737fa4a7f724ff866"))
            #expect(build115.contains("42571631809bae370cf8650d92b5a3cee37c98f827663db61b13c81b692911cf"))
            #expect(build115.contains("shasum -a 256 --check SHA256SUMS"))
        }
        #expect(build115Attended.contains("C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"))
        #expect(build115Unattended.contains("C3C96D96-E455-43FD-B45C-B6351AD553FD"))
        #expect(build115Unattended.contains("UNATTENDED_SMB"))
        #expect(build115Unattended.contains("sqlite3 -readonly -batch"))
        #expect(build116Attended.contains("export PXE_PASS10_BUILD=116"))
        #expect(build116Unattended.contains("export PXE_PASS10_BUILD=116"))
        #expect(build116Attended.contains("run-pass10-windows-attended-smb-build115.sh"))
        #expect(build116Unattended.contains("run-pass10-windows-unattended-smb-build115.sh"))
        #expect(wholePackageInstaller.contains("PXEStudio-local-helper-0.1.0-115-20260902T044234Z.pkg"))
        #expect(wholePackageInstaller.contains("99b99e41d0ce09ff0c2d1979213d948c9378c79ac7b9e87407ae636cb0d1ac3f"))
        #expect(wholePackageInstaller.contains("receipt_version\" == 115 && \"$installed_build\" == 115"))
        #expect(wholePackageInstaller.contains("538a2dbbadcf907fb3910aa69e11b7c80d333950731809ade67129eda80c9a7a"))
        #expect(wholePackageInstaller.contains("pkgutil --pkgs"))
        #expect(wholePackageInstaller.contains("/Applications/IPXease.app"))
        #expect(convenienceRunner.contains(#"exec "$project_root/Scripts/launch-installed-pxease.command" "$@""#))
        #expect(!convenienceRunner.contains("run-pass"))
        #expect(!convenienceRunner.contains("/usr/sbin/installer"))
        #expect(!unattendedConvenienceRunner.contains("/usr/sbin/installer"))
        #expect(unattendedConvenienceRunner.contains("export PXE_PASS10_BUILD=115"))
        #expect(unattendedConvenienceRunner.contains(#"exec "$project_root/Scripts/run-pass10-windows-unattended-smb-build115.sh""#))
        #expect(unattendedConvenienceRunner.contains("PXEStudio-local-helper-0.1.0-115-20260902T044234Z.pkg"))
        #expect(unattendedConvenienceRunner.contains("99b99e41d0ce09ff0c2d1979213d948c9378c79ac7b9e87407ae636cb0d1ac3f"))
        #expect(!convenienceRunner.contains("pkill"))
        #expect(!unattendedConvenienceRunner.contains("pkill"))
        #expect(!convenienceRunner.contains("sharing -r"))
        #expect(!unattendedConvenienceRunner.contains("sharing -r"))
        #expect(!convenienceRunner.contains("launchctl kickstart"))
        #expect(!unattendedConvenienceRunner.contains("launchctl kickstart"))
        #expect(source.contains(#"server_online_stabilization_seconds="${PXE_Q0_PRODUCT_SERVER_STABILIZATION:-90}""#))
        #expect(source.contains("server_readiness_timeout_seconds=360"))
        #expect(source.contains("time.clock_gettime_ns(time.CLOCK_UPTIME_RAW)"))
        #expect(!source.contains("print(time.monotonic_ns())"))
        #expect(source.contains("process-independent monotonic qualification clock did not advance"))
        #expect(source.contains("monotonic clock regressed"))
        #expect(source.contains("stabilization_deadline_ns"))
        #expect(source.contains("server-online-stabilization-complete seconds=$server_online_stabilization_seconds"))
        #expect(source.contains(#"require_online_boundary "240-second deadline final health check""#))
        #expect(!source.contains("stabilization_start_epoch"))
        #expect(source.contains("phase0-ready-file=$phase0_gate_file"))
        #expect(source.contains(#"transaction_log_start_local="$(/bin/date '+%Y-%m-%d %H:%M:%S')""#))
        #expect(!source.contains("transaction_log_start_utc"))
        #expect(source.contains("app marker has no monotonic uptime"))
        #expect(source.contains("runner event has no valid monotonic clock"))
        #expect(source.contains(#"windows_smb_broker_port="${PXE_Q0_PRODUCT_WINDOWS_SMB_BROKER_PORT:-9091}""#))
        #expect(source.contains("authenticated_smb_boundary_ready"))
        #expect(source.contains("efi-e1000e.rom"))
        #expect(source.contains(#"nic_device_arg="e1000e,netdev=net0,mac=$client_mac,romfile=$nic_rom_path""#))
        #expect(source.contains(#"expected_pci_device = 0x10D3"#))
        #expect(source.contains("runtime-health.log"))
        #expect(source.contains("$capture_executable"))
        #expect(source.contains("capture-app-uid"))
        #expect(source.contains("--seabios-code"))
        #expect(source.contains("-bios \"$seabios_code\""))
        #expect(source.contains("guest_memory_mb=\"${PXE_Q0_PRODUCT_MEMORY:-20480}\""))
        #expect(source.contains("--memory <megabytes>     Guest RAM (512..20480 MB; default: 20480)"))
        #expect(source.contains("timeout_seconds=\"${PXE_Q0_PRODUCT_TIMEOUT:-14400}\""))
        #expect(source.contains("capture_duration_seconds=\"${PXE_Q0_PRODUCT_CAPTURE_DURATION:-14400}\""))
        #expect(source.contains("--timeout <seconds>      Bounded QEMU runtime (default: 14400; four hours)"))
        #expect(source.contains("--capture-duration <s>   Capture lifetime (5..14400 seconds; default: 14400)"))
        #expect(source.contains("guest-exit-required: $require_guest_exit"))
        #expect(source.contains("qemu-exited-before-timeout: $qemu_exited_before_timeout"))
        #expect(source.contains("qemu-runtime-bound-reached: $qemu_runtime_bound_reached"))
        #expect(source.contains("guest-exit-contract-result: $guest_exit_contract_result"))
        #expect(source.contains("cleanup completed and the lane is not a PASS"))
        #expect(source.contains("adopted_ovmf_code_sha256=\"b44425a582c7ca4f92662942c63d4ed94cbb365d04f62b7428e048cc88cfc22d\""))
        #expect(source.contains("adopted_ovmf_vars_sha256=\"5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e\""))
        #expect(source.contains("/Library/Application Support/PXE Studio/State/firmware"))
        #expect(source.contains("pass04-q0-uefi-q1-linux-manual-20260815T170430Z"))
        #expect(source.contains("default UEFI code is not the accepted PXE-capable OVMF fixture"))
        #expect(source.contains("ovmf-capability-policy: default-is-hash-bound-network-capable-pass04-fixture"))
        #expect(source.contains("query-status"))
        #expect(source.contains("QEMU_RUNNING_QMP"))
        #expect(source.contains(#"/usr/bin/mktemp -d "/private/tmp/pxe-q0-qmp."#))
        #expect(source.contains(#"-qmp "unix:$qmp_socket,server=on,wait=off""#))
        #expect(source.contains("qmp-socket-removed: $qmp_socket_removed"))
        #expect(source.contains("qmp-runtime-directory-removed: $qmp_runtime_directory_removed"))
        #expect(source.contains(#"swtpm_bin="${PXE_Q0_PRODUCT_SWTPM:-/opt/homebrew/bin/swtpm}""#))
        #expect(source.contains(#"expected_swtpm_sha256="${PXE_Q0_PRODUCT_SWTPM_SHA256:-538a2dbbadcf907fb3910aa69e11b7c80d333950731809ade67129eda80c9a7a}""#))
        #expect(source.contains("swtpm executable SHA-256 does not match the pinned qualification tool"))
        #expect(source.contains("tpm-policy: REQUIRED_REAL_TPM2_EMULATOR"))
        #expect(source.contains(#"/usr/bin/mktemp -d "/private/tmp/pxe-q0-tpm."#))
        #expect(source.contains(#"--ctrl "type=unixio,path=$tpm_socket,mode=0600,terminate""#))
        #expect(source.contains(#"-chardev "socket,id=chrtpm,path=$tpm_socket""#))
        #expect(source.contains(#"-tpmdev "emulator,id=tpm0,chardev=chrtpm""#))
        #expect(source.contains(#"-device "tpm-crb,tpmdev=tpm0""#))
        #expect(source.contains("query-tpm"))
        #expect(source.contains("TPM_EMULATOR_READY_PRE_QEMU"))
        #expect(source.contains("tpm-cleanup-result: $tpm_cleanup_result"))
        #expect(source.contains("tpm-socket-removed: $tpm_socket_removed"))
        #expect(source.contains("tpm-runtime-directory-removed: $tpm_runtime_directory_removed"))
        #expect(!source.contains("swtpm socket --daemon"))
        #expect(!source.contains(#"-qmp "unix:$evidence_root/qmp.sock"#))
        #expect(source.contains("LIVE_SERVICE_READY_PRE_QEMU"))
        #expect(source.contains("dnsmasq-config-validation.json"))
        #expect(source.contains("dnsmasq_tftp_directives_absent"))
        #expect(source.contains("mini-tftp-live/xpc-install-receipt.json"))
        #expect(source.contains("no_unexpected_files"))
        #expect(source.contains("data-plane-topology.json"))
        #expect(source.contains("transaction-cleanup-result: PASS"))
        #expect(source.contains("helper-cleanup-policy: observe-only-never-recycle"))
        #expect(!source.contains("cleanup-helper-recovery-begin"))
        #expect(!source.contains("helper-cleanup-recovery: $helper_cleanup_recovery"))
        #expect(source.contains("for cleanup_attempt in {1..360}"))
        #expect(!source.contains("cleanup_attempt == 240"))
        #expect(!source.contains("cleanup_attempt == 60"))
        #expect(source.contains("restart_installed_helper()"))
        #expect(source.contains("helper_restart_deadline=$(( SECONDS + 45 ))"))
        #expect(source.contains("helper bootstrap did not settle within 45 seconds"))
        #expect(source.contains("helper was not running with exact root identity within 45 seconds"))
        #expect(source.contains(#"helper_expected_identity="0|0|$helper_executable --runner-only""#))
        #expect(source.contains("restart_installed_helper launch"))
        #expect(!source.contains("restart_installed_helper cleanup"))
        #expect(source.contains("helper-restart-log: $helper_restart_log"))
        #expect(!source.contains("/bin/launchctl kickstart -k system/dev.pxestudio.daemon"))
        #expect(source.contains("remaining-smb-verification-mounts"))
        #expect(source.contains("smb_verification_mounts"))
        #expect(source.contains("transaction-completed-utc"))
        #expect(source.contains("evidence-owner-handoff"))
        #expect(source.contains("pid,ppid,ruid,uid,user,command"))
        #expect(!source.contains("pid,ppid,ruid,euid,user,command"))
        #expect(!source.contains(#"pkill -TERM -f "Contents/MacOS/PXE Studio""#))

        let varsPreparation = try #require(source.range(of: #"cp -p "$ovmf_vars" "$vars_copy""#)?.lowerBound)
        let diskPreparation = try #require(source.range(of: "/usr/bin/mkfile -n")?.lowerBound)
        let helperRestart = try #require(source.range(of: #"transaction_event "helper-restart-complete"#)?.lowerBound)
        let launchRequest = try #require(source.range(of: #"transaction_event "launch-request"#)?.lowerBound)
        let appLaunchRange = try #require(source.range(of: "launchctl asuser"))
        let appLaunch = appLaunchRange.lowerBound
        let appIdentity = try #require(source.range(of: #"transaction_event "app-identity-ready"#)?.lowerBound)
        let catalogReady = try #require(source.range(of: #"transaction_event "catalog-ready"#)?.lowerBound)
        let startupComplete = try #require(source.range(of: #"transaction_event "startup-stabilization-complete"#)?.lowerBound)
        let outerPreflightWait = try #require(source.range(of: #"transaction_event "outer-preflight-wait-begin"#)?.lowerBound)
        let phase0Begin = try #require(source.range(of: #"transaction_event "phase0-preflight-begin"#)?.lowerBound)
        let phase0Complete = try #require(source.range(of: #"transaction_event "phase0-preflight-complete"#)?.lowerBound)
        let phase0GateReleased = try #require(source.range(of: #"transaction_event "phase0-preflight-gate-released"#)?.lowerBound)
        let outerPreflightApproved = try #require(source.range(of: #"transaction_event "outer-preflight-approved"#)?.lowerBound)
        let serverReadinessWait = try #require(source.range(of: #"transaction_event "server-readiness-wait"#)?.lowerBound)
        let serviceStarted = try #require(source.range(of: #"transaction_event "server-readiness-complete"#)?.lowerBound)
        let inAppOrderVerified = try #require(source.range(of: #"transaction_event "in-app-order-verified"#)?.lowerBound)
        let serverStabilization = try #require(source.range(of: #"transaction_event "server-online-stabilization-wait"#)?.lowerBound)
        let serverFinalHealth = try #require(source.range(of: #"transaction_event "server-online-stabilization-final-health"#)?.lowerBound)
        let serverStabilizationComplete = try #require(source.range(of: #"transaction_event "server-online-stabilization-complete"#)?.lowerBound)
        let smbEvidence = try #require(source.range(of: #"transaction_event "smb-helper-pre-qemu-log-retained"#)?.lowerBound)
        let preQEMUEvidence = try #require(source.range(of: #"transaction_event "pre-qemu-evidence-retained"#)?.lowerBound)
        let preQEMUFinalBoundary = try #require(source.range(of: #"transaction_event "pre-qemu-final-boundary"#)?.lowerBound)
        let tpmStart = try #require(source.range(of: #"transaction_event "tpm-emulator-start-begin"#)?.lowerBound)
        let tpmReady = try #require(source.range(of: #"transaction_event "tpm-emulator-started"#)?.lowerBound)
        let qemuSpawn = try #require(source.range(of: "Starting bounded QEMU client")?.lowerBound)
        let restartToLaunch = source[helperRestart..<appLaunchRange.upperBound]
        #expect(!restartToLaunch.contains("run-phase0-evidence.sh"))
        #expect(!restartToLaunch.contains("shasum"))
        #expect(!restartToLaunch.contains("mkfile"))
        #expect(!restartToLaunch.contains(#"cp -p "$ovmf_vars""#))
        #expect(varsPreparation < helperRestart)
        #expect(diskPreparation < helperRestart)
        #expect(helperRestart < launchRequest)
        #expect(launchRequest < appLaunch)
        #expect(appLaunch < appIdentity)
        #expect(appIdentity < catalogReady)
        #expect(catalogReady < startupComplete)
        #expect(startupComplete < outerPreflightWait)
        #expect(outerPreflightWait < phase0Begin)
        #expect(startupComplete < phase0Begin)
        #expect(phase0Begin < phase0Complete)
        #expect(phase0Complete < phase0GateReleased)
        #expect(phase0GateReleased < outerPreflightApproved)
        #expect(outerPreflightApproved < serverReadinessWait)
        #expect(serverReadinessWait < serviceStarted)
        #expect(serviceStarted < inAppOrderVerified)
        #expect(inAppOrderVerified < serverStabilization)
        #expect(serviceStarted < serverStabilization)
        #expect(serverStabilization < serverFinalHealth)
        #expect(serverFinalHealth < serverStabilizationComplete)
        #expect(serverStabilization < serverStabilizationComplete)
        #expect(serverStabilizationComplete < smbEvidence)
        #expect(smbEvidence < preQEMUEvidence)
        #expect(preQEMUEvidence < preQEMUFinalBoundary)
        #expect(preQEMUFinalBoundary < tpmStart)
        #expect(tpmStart < tpmReady)
        #expect(tpmReady < qemuSpawn)
        #expect(preQEMUFinalBoundary < qemuSpawn)
    }

    @Test("pre-QEMU order verifier executes its retained-event fixture")
    func preQEMUOrderVerifierExecutes() throws {
        let source = try scriptSource("Scripts/run-q0-product-transaction.sh")
        let blockStartMarker = #""$restart_helper_before_launch" <<'PYEOF'"#
        let blockStart = try #require(source.range(of: blockStartMarker)?.upperBound)
        let blockEnd = try #require(
            source.range(
                of: "\nPYEOF\n\nexisting_qemu_pids",
                range: blockStart..<source.endIndex
            )?.lowerBound
        )
        let verifier = String(source[blockStart..<blockEnd])
        let regexImport = try #require(verifier.range(of: "import re")?.lowerBound)
        let regexUse = try #require(verifier.range(of: "re.search")?.lowerBound)
        #expect(regexImport < regexUse)

        let fixtureRoot = try temporaryDirectory(named: "pre-qemu-order-verifier")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let verifierURL = fixtureRoot.appendingPathComponent("verify.py")
        let eventsURL = fixtureRoot.appendingPathComponent("transaction-events.log")
        let outputURL = fixtureRoot.appendingPathComponent("result.json")
        try verifier.write(to: verifierURL, atomically: true, encoding: .utf8)
        let markers = [
            "evidence-root-created",
            "helper-restart-begin",
            "helper-restart-complete",
            "launch-request",
            "app-identity-ready",
            "catalog-ready",
            "startup-stabilization-wait",
            "startup-stabilization-complete",
            "outer-preflight-wait-begin",
            "phase0-preflight-begin",
            "phase0-preflight-complete",
            "phase0-preflight-gate-released",
            "outer-preflight-approved",
            "server-readiness-wait",
            "server-readiness-complete",
            "in-app-order-verified",
            "server-online-stabilization-wait",
            "server-online-stabilization-final-health",
            "server-online-stabilization-complete",
            "smb-helper-pre-qemu-log-retained",
            "pre-qemu-evidence-retained",
            "pre-qemu-final-boundary",
        ]
        let events = markers.enumerated().map { index, marker in
            "transaction-event: utc=2026-08-28T00:00:00Z monotonic-ns=\(1_000_000 + index) offset-ms=\(index) event=\(marker)"
        }.joined(separator: "\n") + "\n"
        try events.write(to: eventsURL, atomically: true, encoding: .utf8)

        let result = try run(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: [verifierURL.path, eventsURL.path, outputURL.path, "1"],
            environment: [:]
        )
        #expect(result.status == 0, Comment(rawValue: result.output))
        let retainedResult = try String(contentsOf: outputURL, encoding: .utf8)
        #expect(retainedResult.contains(#""result": "PASS""#))
    }

    @Test("app order verifier retains an asynchronous terminal Online transition")
    func appOrderVerifierExecutes() throws {
        let source = try scriptSource("Scripts/run-q0-product-transaction.sh")
        let blockStartMarker =
            #""$windows_source_mode" "$capture_startup_stabilization_seconds" <<'PYEOF'"#
        let blockStart = try #require(source.range(of: blockStartMarker)?.upperBound)
        let blockEnd = try #require(
            source.range(
                of: "\nPYEOF\ntransaction_event \"in-app-order-verified state=passed\"",
                range: blockStart..<source.endIndex
            )?.lowerBound
        )
        let verifier = String(source[blockStart..<blockEnd])
        #expect(verifier.contains(#"{"starting", "degraded", "online"}"#))
        #expect(verifier.contains(
            #"qualification-capture: service-started phase=online status=none"#
        ))
        #expect(!verifier.contains(
            #"qualification-capture: server-start-complete phase=online","#
        ))

        let fixtureRoot = try temporaryDirectory(named: "app-order-verifier")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let verifierURL = fixtureRoot.appendingPathComponent("verify.py")
        let logURL = fixtureRoot.appendingPathComponent("capture-app.log")
        let outputURL = fixtureRoot.appendingPathComponent("result.json")
        try verifier.write(to: verifierURL, atomically: true, encoding: .utf8)

        let fixedMarkers = [
            "qualification-capture: launch-request",
            "qualification-capture: catalog-ready",
            "qualification-capture: startup-stabilization-begin seconds=90",
            "qualification-capture: startup-stabilization-complete seconds=90",
            "qualification-capture: outer-preflight-wait-begin",
            "qualification-capture: outer-preflight-approved",
            "qualification-capture: preflight-begin phase=offline",
            "qualification-capture: preflight-complete state=passed checks=10",
            "qualification-capture: smb-profile-token-consumed",
            "qualification-capture: preflight-approved server-start-begin",
        ]

        func execute(
            phase: String,
            status: String,
            terminalMarker: String =
                "qualification-capture: service-started phase=online status=none"
        ) throws -> (status: Int32, output: String) {
            var markers = fixedMarkers
            markers.append(
                "qualification-capture: server-start-complete phase=\(phase) status=\(status)"
            )
            markers.append(terminalMarker)
            let log = markers.enumerated().map { index, marker in
                "\(marker) event-utc=2026-09-01T21:18:\(String(format: "%02d", index))Z uptime-ns=\(1_000_000 + index)"
            }.joined(separator: "\n") + "\n"
            try log.write(to: logURL, atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(at: outputURL)
            return try run(
                executable: URL(fileURLWithPath: "/usr/bin/python3"),
                arguments: [
                    verifierURL.path,
                    logURL.path,
                    outputURL.path,
                    "authenticated-smb",
                    "90",
                ],
                environment: [:]
            )
        }

        for phase in ["starting", "degraded", "online"] {
            let result = try execute(
                phase: phase,
                status: phase == "online" ? "none" : "runner observation pending"
            )
            #expect(result.status == 0, Comment(rawValue: result.output))
            let retained = try String(contentsOf: outputURL, encoding: .utf8)
            #expect(retained.contains(#""result": "PASS""#))
            #expect(retained.contains(#""phase": "\#(phase)""#))
        }

        let offline = try execute(phase: "offline", status: "not ready")
        #expect(offline.status != 0)
        #expect(offline.output.contains("unsupported interim phase: offline"))

        let nonterminal = try execute(
            phase: "degraded",
            status: "runner observation pending",
            terminalMarker: "qualification-capture: service-started phase=degraded status=not-ready"
        )
        #expect(nonterminal.status != 0)
        #expect(nonterminal.output.contains(
            "service-started phase=online status=none', found 0"
        ))
    }

    @Test("pre-QEMU publication verifier accepts only the current isolated capture manifest")
    func preQEMUPublicationVerifierExecutes() throws {
        let source = try scriptSource("Scripts/run-q0-product-transaction.sh")
        let blockStartMarker = #""$evidence_root/publication-live" <<'PYEOF'"#
        let blockStart = try #require(source.range(of: blockStartMarker)?.upperBound)
        let blockEnd = try #require(
            source.range(
                of: "\nPYEOF\n\n# Retain the live current-tip service ownership",
                range: blockStart..<source.endIndex
            )?.lowerBound
        )
        let verifier = String(source[blockStart..<blockEnd])
        #expect(verifier.contains(#"manifest.get("schemaVersion") != 5"#))
        #expect(verifier.contains(#"manifest.get("publicationKind") != "qualificationCapture""#))
        #expect(verifier.contains(#""catalogueSnapshot" in manifest"#))
        #expect(verifier.contains(#"manifest.get("qualificationAdmissions") != []"#))
        #expect(!verifier.contains(#"manifest.get("schemaVersion") != 3"#))

        let fixtureRoot = try temporaryDirectory(named: "pre-qemu-publication-verifier")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let verifierURL = fixtureRoot.appendingPathComponent("verify.py")
        let fixtureURL = fixtureRoot.appendingPathComponent("fixture.py")
        try verifier.write(to: verifierURL, atomically: true, encoding: .utf8)
        let fixture = #"""
        import hashlib
        import json
        import os
        import pathlib
        import subprocess
        import sys

        verifier = pathlib.Path(sys.argv[1])
        root = pathlib.Path(sys.argv[2]).resolve()
        image_id = "B6F0B93D-374A-4E28-B4AF-5C02B5B1B49B"
        profile_id = "C3C96D96-E455-43FD-B45C-B6351AD553FD"
        other_profile_id = "D4D07EA7-F566-440E-A56D-C7462BE664AE"
        server = "192.0.2.20"
        port = 9090


        def digest_bytes(value):
            return hashlib.sha256(value).hexdigest()


        def write_case(name, mutate=None):
            case_root = root / name
            boot_root = case_root / "Library" / "Boot"
            generation_id = "865C0670-0355-41C1-B3E4-E23964C79A8C"
            generation = boot_root / "Generations" / generation_id
            profile_directory = generation / "Profiles"
            profile_directory.mkdir(parents=True)
            active = boot_root / "Active"
            os.symlink("Generations/" + generation_id, active)

            menu = (
                "#!ipxe\n"
                + "chain http://" + server + ":" + str(port)
                + "/boot/profile/" + profile_id + ".ipxe\n"
            ).encode()
            profile = (
                "#!ipxe\n"
                + "kernel http://" + server + ":" + str(port)
                + "/assets/" + image_id + "/runtime/wimboot\n"
                + "initrd http://" + server + ":" + str(port)
                + "/assets/" + image_id + "/sources/boot.wim boot.wim\n"
                + "boot\n"
            ).encode()
            (generation / "menu.ipxe").write_bytes(menu)
            (profile_directory / (profile_id + ".ipxe")).write_bytes(profile)
            live_menu = case_root / "live-menu.ipxe"
            live_profile = case_root / "live-profile.ipxe"
            live_menu.write_bytes(menu)
            live_profile.write_bytes(profile)

            assets = []
            for route_suffix, relative_suffix, value in (
                ("runtime/wimboot", "runtime/wimboot", b"fixture-wimboot"),
                ("sources/boot.wim", "sources/boot.wim", b"fixture-boot-wim"),
            ):
                relative = "Payloads/" + image_id + "/assets/" + relative_suffix
                destination = generation / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(value)
                assets.append({
                    "route": "/assets/" + image_id + "/" + route_suffix,
                    "relativePath": relative,
                    "sha256": digest_bytes(value),
                    "byteCount": len(value),
                })

            menu_entry_id = "profile-" + profile_id.lower()
            manifest = {
                "schemaVersion": 5,
                "generationID": generation_id,
                "operationID": "11111111-2222-4333-8444-555555555555",
                "createdAt": "2026-09-01T20:00:00Z",
                "catalogSchemaVersion": 1,
                "catalogRevision": 165,
                "catalogSHA256": "0" * 64,
                "endpoint": {"address": server, "port": port},
                "imageIDs": [image_id],
                "profileIDs": [profile_id],
                "menuEntries": [{
                    "id": menu_entry_id,
                    "profileID": profile_id,
                    "imageID": image_id,
                    "title": "UNATTENDED_SMB",
                    "allowedFirmware": ["legacyBIOS", "uefiX64"],
                    "scriptPath": "boot/profile/" + profile_id + ".ipxe",
                }],
                "menuDefaultEntryID": menu_entry_id,
                "menuTimeoutMilliseconds": 8000,
                "publicationKind": "qualificationCapture",
                "qualificationRequiredProfileIDs": [],
                "qualificationAdmissions": [],
                "scripts": [
                    {
                        "route": "/boot/menu.ipxe",
                        "relativePath": "menu.ipxe",
                        "sha256": digest_bytes(menu),
                        "byteCount": len(menu),
                    },
                    {
                        "route": "/boot/profile/" + profile_id + ".ipxe",
                        "relativePath": "Profiles/" + profile_id + ".ipxe",
                        "sha256": digest_bytes(profile),
                        "byteCount": len(profile),
                    },
                ],
                "assets": assets,
            }
            if mutate is not None:
                mutate(manifest)
            encoded = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
            (generation / "manifest.json").write_bytes(encoded)
            (generation / "manifest.sha256").write_text(digest_bytes(encoded) + "\n")
            return active, live_menu, live_profile, case_root / "publication-live"


        def run_case(name, mutate=None, expected_error=None):
            active, menu, profile, output = write_case(name, mutate)
            result = subprocess.run(
                [
                    sys.executable,
                    str(verifier),
                    str(active),
                    str(menu),
                    str(profile),
                    image_id,
                    profile_id,
                    server,
                    str(port),
                    str(output),
                ],
                text=True,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
            )
            if expected_error is None:
                if result.returncode != 0:
                    raise AssertionError(name + " unexpectedly failed: " + result.stdout)
                if not (output / "verification.json").is_file():
                    raise AssertionError(name + " did not retain verification.json")
            elif result.returncode == 0 or expected_error not in result.stdout:
                raise AssertionError(
                    name + " did not fail closed with " + repr(expected_error)
                    + ": " + result.stdout
                )


        run_case("valid")
        run_case(
            "legacy-schema",
            lambda value: value.__setitem__("schemaVersion", 3),
            "not current manifest schema 5",
        )
        run_case(
            "normal-publication",
            lambda value: value.__setitem__("publicationKind", "normal"),
            "not an isolated qualification capture",
        )
        run_case(
            "catalogue-capability",
            lambda value: value.__setitem__("catalogueSnapshot", {"entries": []}),
            "carries catalogue selection capabilities",
        )
        run_case(
            "durable-admission",
            lambda value: value.__setitem__("qualificationAdmissions", [{}]),
            "carries durable campaign admissions",
        )
        run_case(
            "wrong-profile",
            lambda value: value.__setitem__("profileIDs", [other_profile_id]),
            "does not match the exact requested capture profile",
        )
        """#
        try fixture.write(to: fixtureURL, atomically: true, encoding: .utf8)

        let result = try run(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: [fixtureURL.path, verifierURL.path, fixtureRoot.path],
            environment: [:]
        )
        #expect(result.status == 0, Comment(rawValue: result.output))
    }

    @Test("pre-QEMU proxy verifier binds the sealed digest-named runner copy")
    func preQEMUProxyExecutableVerifierExecutes() throws {
        let source = try scriptSource("Scripts/run-q0-product-transaction.sh")
        let functionStart = try #require(
            source.range(of: "def validate_retained_proxy_executable(")?.lowerBound
        )
        let functionEnd = try #require(
            source.range(
                of: "\n\ndef process(",
                range: functionStart..<source.endIndex
            )?.lowerBound
        )
        let validator = String(source[functionStart..<functionEnd])
        #expect(source.contains(
            #"dnsmasq_runner_root="/Library/Application Support/PXE Studio/Runner""#
        ))
        #expect(source.contains(
            #"dnsmasq_config_live="${PXE_Q0_PRODUCT_DNSMASQ_CONFIG:-$dnsmasq_runner_root/dnsmasq.conf}""#
        ))
        #expect(!source.contains(
            #"PXE_Q0_PRODUCT_DNSMASQ_CONFIG:-/Library/Application Support/PXE Studio/State/dnsmasq.conf"#
        ))
        #expect(source.contains(
            #"if "--conf-file=" + live_dnsmasq_config not in proxy["command"]:"#
        ))
        #expect(source.contains(
            #"/bin/cp -p "$dnsmasq_process_ledger_live" "$dnsmasq_process_ledger_evidence""#
        ))
        #expect(source.contains("root-owned-digest-named-runner-copy"))
        #expect(validator.contains("stat.S_IMODE(metadata.st_mode) != 0o500"))
        #expect(validator.contains("metadata.st_nlink != 1"))

        let fixtureRoot = try temporaryDirectory(named: "pre-qemu-proxy-verifier")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let blockStartMarker = #""$mini_tftp_evidence_root/xpc-install-receipt.json" <<'PYEOF'"#
        let blockStart = try #require(source.range(of: blockStartMarker)?.upperBound)
        let blockEnd = try #require(
            source.range(
                of: "\nPYEOF\n\n{\n  print \"PXEase Slice J product transaction\"",
                range: blockStart..<source.endIndex
            )?.lowerBound
        )
        let topologyVerifier = String(source[blockStart..<blockEnd])
        let topologyVerifierURL = fixtureRoot.appendingPathComponent("topology-verifier.py")
        try topologyVerifier.write(
            to: topologyVerifierURL,
            atomically: true,
            encoding: .utf8
        )
        let compilation = try run(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-m", "py_compile", topologyVerifierURL.path],
            environment: [:]
        )
        #expect(compilation.status == 0, Comment(rawValue: compilation.output))

        let fixtureURL = fixtureRoot.appendingPathComponent("fixture.py")
        let fixture = #"""
        import hashlib
        import json
        import os
        import pathlib
        import stat
        import sys


        def digest(path):
            value = hashlib.sha256()
            with pathlib.Path(path).open("rb") as handle:
                for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                    value.update(chunk)
            return value.hexdigest()


        \#(validator)


        root = pathlib.Path(sys.argv[1]).resolve()
        owner = os.getuid()
        group = os.getgid()
        pid = 4242
        source = root / "installed-dnsmasq"
        source_bytes = b"sealed-installed-dnsmasq-fixture"
        source.write_bytes(source_bytes)
        os.chmod(source, 0o500)
        source_digest = digest(source)


        def run_case(name, mutation=None, expected_error=None):
            case_root = root / name
            state_root = case_root / "Runner"
            installation_root = state_root / "Executables"
            installation_root.mkdir(parents=True)
            os.chmod(state_root, 0o700)
            os.chmod(installation_root, 0o700)
            retained_executable = installation_root / ("dnsmasq-" + source_digest)
            retained_executable.write_bytes(source_bytes)
            os.chmod(retained_executable, 0o500)
            ledger = {
                "role": "dnsmasq",
                "processIdentifier": pid,
                "startTimeSeconds": 1_788_292_815,
                "executablePath": str(retained_executable),
            }
            if mutation == "runtime-bytes":
                os.chmod(retained_executable, 0o600)
                retained_executable.write_bytes(b"tampered-runtime")
                os.chmod(retained_executable, 0o500)
            elif mutation == "runtime-mode":
                os.chmod(retained_executable, 0o700)
            elif mutation == "runtime-symlink":
                retained_executable.unlink()
                retained_executable.symlink_to(source)
            elif mutation == "wrong-pid":
                ledger["processIdentifier"] = pid + 1
            elif mutation == "extra-ledger-key":
                ledger["unexpected"] = True

            encoded = json.dumps(ledger, sort_keys=True, separators=(",", ":")).encode()
            live_ledger = state_root / "dnsmasq-process.json"
            retained_ledger = case_root / "retained-dnsmasq-process.json"
            live_ledger.write_bytes(encoded)
            retained_ledger.write_bytes(
                encoded if mutation != "retained-ledger-drift" else encoded + b"\n"
            )
            os.chmod(live_ledger, 0o600)
            os.chmod(retained_ledger, 0o600)

            try:
                result = validate_retained_proxy_executable(
                    source,
                    installation_root,
                    live_ledger,
                    retained_ledger,
                    pid,
                    owner,
                    group,
                )
            except SystemExit as exc:
                if expected_error is None or expected_error not in str(exc):
                    raise AssertionError(name + " failed unexpectedly: " + str(exc))
            else:
                if expected_error is not None:
                    raise AssertionError(name + " did not fail closed")
                executable, observed_ledger, ledger_sha = result
                if executable != retained_executable or observed_ledger != ledger:
                    raise AssertionError(name + " returned the wrong retained identity")
                if ledger_sha != hashlib.sha256(encoded).hexdigest():
                    raise AssertionError(name + " returned the wrong ledger digest")


        run_case("valid")
        run_case(
            "runtime-bytes",
            "runtime-bytes",
            "does not match the installed bundle digest",
        )
        run_case(
            "runtime-mode",
            "runtime-mode",
            "not an exact root-owned 0500 file",
        )
        run_case(
            "runtime-symlink",
            "runtime-symlink",
            "not an exact root-owned 0500 file",
        )
        run_case(
            "wrong-pid",
            "wrong-pid",
            "does not bind the live listener PID",
        )
        run_case(
            "extra-ledger-key",
            "extra-ledger-key",
            "has an unsupported shape",
        )
        run_case(
            "retained-ledger-drift",
            "retained-ledger-drift",
            "changed during capture",
        )
        """#
        try fixture.write(to: fixtureURL, atomically: true, encoding: .utf8)

        let result = try run(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: [fixtureURL.path, fixtureRoot.path],
            environment: [:]
        )
        #expect(result.status == 0, Comment(rawValue: result.output))
    }

    @Test("qualification capture retains the actual mini-TFTP XPC install receipt")
    func qualificationCaptureMiniTFTPReceiptContract() throws {
        let inProcess = try scriptSource("Sources/PXEStudioApp/InProcessStudioService.swift")
        let runner = try scriptSource("Sources/PXEStudioApp/StudioService.swift")
        let appModel = try scriptSource("Sources/PXEStudioApp/StudioAppModel.swift")

        #expect(inProcess.contains("MiniTFTPEvidenceRecord"))
        #expect(inProcess.contains("mini-tftp-installed="))
        #expect(inProcess.contains("receipt.boundPort == 69"))
        #expect(inProcess.contains("receipt.entryCount == manifest.entries.count"))
        #expect(inProcess.contains("receipt.totalPayloadBytes == manifest.totalPayloadBytes"))
        #expect(inProcess.contains("combinedPhase(backendState:"))
        #expect(runner.contains("case .miniTFTPPayloadInstalled(let result)"))
        #expect(runner.contains("async throws -> MiniTFTPPayloadInstallResult"))
        #expect(appModel.contains("server-start-complete phase="))
        #expect(appModel.contains("if snapshot.phase == .online { break }"))
        #expect(appModel.contains("serviceReadinessTimedOut"))
        #expect(appModel.contains("service-started phase="))
        #expect(appModel.contains("isQualificationCaptureRunning"))
        // An explicit capture retains the operator's Stop control.
        #expect(!appModel.contains("server-toggle-refused=qualification-capture-active"))
        #expect(!appModel.contains("if self.qualificationCaptureActive {"))
        #expect(appModel.contains("it still needs the ordinary observation heartbeat"))
    }

    @Test("existing-server Windows runner waits for the complete SMB boundary and uses a WinPE inbox NIC")
    func existingServerWindowsRunnerContract() throws {
        let source = try scriptSource("Scripts/run-windows-existing-server-qemu.sh")

        #expect(source.contains("live_boundary_ready"))
        #expect(source.contains("PXE_EXISTING_SERVER_BROKER_PORT:-9091"))
        #expect(source.contains("efi-e1000e.rom"))
        #expect(source.contains(#"-device "e1000e,netdev=net0,mac=$client_mac,romfile=$nic_rom""#))
        #expect(source.contains("runtime-health.log"))
        #expect(!source.contains("sleep \"$stabilization_seconds\""))
    }

    @Test("protected SMB transaction executes local Setup against the read-only network image")
    func protectedSMBLocalSetupContract() throws {
        let runner = try scriptSource("Scripts/run-q0-product-transaction.sh")
        let acl = try scriptSource("Sources/PXEServiceKit/MacOSWindowsSMBSessionACL.swift")
        let appProof = try scriptSource("Sources/PXEServiceKit/WindowsSMBAppVerification.swift")
        let mountProcess = try scriptSource(
            "Sources/PXEServiceKit/WindowsSMBVerificationMountProcess.swift"
        )
        let bootstrap = try scriptSource("Tools/WinPEBootstrap/src/main.rs")
        let sourceDiagnostic = try scriptSource(
            "Tools/WinPEBootstrap/src/source_diagnostic.rs"
        )
        let session = try scriptSource("Sources/PXEServiceKit/WindowsInstallSessionManager.swift")

        #expect(runner.contains("authenticated SMB Setup source read permission verified"))
        #expect(runner.contains("client-enforced SMB mount evidence verified"))
        #expect(runner.contains("protected_smb_app_health_ready"))
        #expect(runner.contains("$capture_home/Library/Application Support/PXEase/State/service-events.sqlite3"))
        #expect(runner.contains("-cmd '.timeout 3000'"))
        #expect(!runner.contains("PRAGMA busy_timeout=3000"))
        #expect(runner.contains("native SMB daemon lease acquisition"))
        #expect(runner.contains("PXEase-owned protected share/lease"))
        #expect(runner.contains("signed/encrypted read-only SMB3 verification complete"))
        #expect(runner.contains("app-smb-health-contradiction"))
        #expect(!runner.contains("smbutil statshares evidence verified"))
        #expect(!runner.contains("/usr/bin/smbutil"))
        #expect(acl.range(of: "case readExecutableFile") == nil)
        #expect(acl.contains("ACL_READ_DATA, ACL_READ_ATTRIBUTES, ACL_READ_EXTATTRIBUTES"))
        #expect(acl.contains("ACL_READ_SECURITY, ACL_SYNCHRONIZE"))
        #expect(appProof.contains("Darwin.access(setupExecutable.path, R_OK)"))
        #expect(mountProcess.contains("protocol_vers_map=4"))
        #expect(mountProcess.contains("signing_required=yes"))
        #expect(mountProcess.contains("force_sess_encrypt=yes"))
        #expect(mountProcess.contains("force_share_encrypt=yes"))
        #expect(mountProcess.contains("/etc/nsmb.conf"))
        #expect(!mountProcess.contains("smbutil"))
        #expect(bootstrap.contains("sources\\\\install.wim"))
        #expect(bootstrap.contains("Windows denied read access to the authenticated install image"))
        #expect(bootstrap.contains("GENERIC_READ | GENERIC_EXECUTE"))
        #expect(bootstrap.contains("CreateFileW("))
        #expect(bootstrap.contains("deviceless UNC connection"))
        #expect(bootstrap.contains("detach_mapped_share_windows"))
        #expect(bootstrap.contains("cancel_connection_windows(drive, false)"))
        #expect(sourceDiagnostic.contains("MAX_TREE_ENTRIES"))
        #expect(sourceDiagnostic.contains(#"("Boot", TreeTraversal::Recursive)"#))
        #expect(sourceDiagnostic.contains(#"("Efi", TreeTraversal::Recursive)"#))
        #expect(sourceDiagnostic.contains(#"("Sources", TreeTraversal::TopLevel)"#))
        #expect(sourceDiagnostic.contains("sources=top-level"))
        #expect(sourceDiagnostic.contains("required-setup-files=explicit"))
        #expect(sourceDiagnostic.contains("range_offsets(metadata.len(), chunk_size)"))
        #expect(sourceDiagnostic.contains("mapped-versus-unc both-identities-match"))
        #expect(sourceDiagnostic.contains(
            "temporary-drive=detached authenticated-unc=ready-for-setup"
        ))
        #expect(session.contains("X:\\\\setup.exe /installfrom %PXE_INSTALL_IMAGE%"))
        #expect(session.contains("if exist Z:\\\\sources\\\\install.wim goto drive_mapping_retained"))
        #expect(session.contains("deviceless authenticated UNC source"))
        #expect(session.range(of: "X:\\\\sources\\\\setup.exe") == nil)
        #expect(session.contains(#"PXE_SOURCE_ROOT=\\\\\(serverAddress.rawValue)\\\(shareName)"#))
        #expect(session.contains("%PXE_SOURCE_ROOT%\\\\sources\\\\install.wim"))
        #expect(session.range(of: "Z:\\\\setup.exe") == nil)
        #expect(session.components(separatedBy: " --host ").count == 2)
    }

    @Test("Pass 03 manifest writer cannot force PASS over missing live evidence")
    func q0ManifestWriterIsFailClosed() throws {
        let source = try scriptSource("Scripts/write-q0-evidence-manifest.py")

        #expect(source.contains("has no option that"))
        #expect(!source.contains("--result"))
        #expect(source.contains("query-status"))
        #expect(source.contains("mini-tftp-live/xpc-install-receipt.json"))
        #expect(source.contains("dnsmasq_tftp_directives_absent"))
        #expect(source.contains("service-started phase=online"))
        #expect(source.contains("transaction-cleanup-result"))
        #expect(source.contains("transaction SMB verification mount cleanup did not pass"))
        #expect(source.contains("transaction QMP socket cleanup did not pass"))
        #expect(source.contains("transaction QMP runtime-directory cleanup did not pass"))
        #expect(source.contains("transaction TPM emulator cleanup did not pass"))
        #expect(source.contains("transaction TPM socket cleanup did not pass"))
        #expect(source.contains("transaction TPM runtime-directory cleanup did not pass"))
        #expect(source.contains("same-run runner ledger"))
        #expect(source.contains(#"expected_pid = services_by_role[role]["pid"]"#))
        #expect(!source.contains(#"runner_pid = services_by_role["TFTP"]["pid"]"#))
        #expect(source.contains("same-process dnsmasq log"))
        #expect(source.contains("timestamp falls outside the same transaction window"))
        #expect(source.contains("working tree is not clean"))
        #expect(source.contains(#"for separator in (": ", "=")"#))
        #expect(source.contains("completion_precision"))
        #expect(source.contains(#".replace("\x08", "")"#))
        #expect(source.contains("route_completed"))
        #expect(!source.contains(#"compact.count("... ok")"#))
        #expect(source.contains("POST_TRANSACTION_ADJUDICATION"))
        #expect(source.contains("transaction source commit is not published in origin/master history"))
        #expect(source.contains("raw_capture_artifacts_rewritten"))
        #expect(!source.contains("b70a3b52e28d7a7cbad7b84074b24a6f617f1a01"))
        #expect(!source.contains("680efd8be5fc3d2939b2bb6bf03404cacf1f3499"))
    }

    @Test("Q0 capture process matcher rejects self and substring matches")
    func q0CaptureProcessMatcherIdentity() throws {
        let matcher = repositoryRoot.appendingPathComponent("Scripts/q0-capture-process-pids.sh")
        let fixtureRoot = try temporaryDirectory(named: "q0-capture-matcher")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }

        // Process enumeration via /bin/ps requires an unsandboxed execution context
        // (such as SwiftPM testing). The Xcode-hosted test runner runs inside the
        // app sandbox where /bin/ps is blocked by macOS sandbox policy.
        do {
            let probe = try run(
                executable: URL(fileURLWithPath: "/bin/ps"),
                arguments: ["-p", String(ProcessInfo.processInfo.processIdentifier), "-o", "pid="],
                environment: [:]
            )
            guard probe.status == 0 else { return }
        } catch {
            return
        }

        let consoleExecutable = URL(fileURLWithPath: "/usr/bin/yes")

        let currentUID = try run(
            executable: URL(fileURLWithPath: "/usr/bin/id"),
            arguments: ["-u"],
            environment: [:]
        )
        #expect(currentUID.status == 0)
        let currentUIDValue = currentUID.output.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(!currentUIDValue.isEmpty)

        let selfInspection = try run(
            executable: matcher,
            arguments: [fixtureRoot.appendingPathComponent("self-inspection-\(UUID().uuidString)/capture-client").path, currentUIDValue],
            environment: [:],
            timeout: 5
        )
        #expect(selfInspection.status == 0)
        #expect(selfInspection.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        let consoleProcess = Process()
        consoleProcess.executableURL = consoleExecutable
        consoleProcess.arguments = []
        consoleProcess.standardOutput = FileHandle.nullDevice
        consoleProcess.standardError = FileHandle.nullDevice
        try consoleProcess.run()
        defer {
            if consoleProcess.isRunning {
                consoleProcess.terminate()
                consoleProcess.waitUntilExit()
            }
        }

        let exact = try run(
            executable: matcher,
            arguments: [consoleExecutable.path, currentUIDValue],
            environment: [:],
            timeout: 5
        )
        #expect(exact.status == 0)
        let exactPIDs = exact.output.split(whereSeparator: \.isNewline).map(String.init)
        #expect(exactPIDs == [String(consoleProcess.processIdentifier)])

        let owner = try run(
            executable: URL(fileURLWithPath: "/bin/ps"),
            arguments: ["-p", String(consoleProcess.processIdentifier), "-o", "ruid=,uid="],
            environment: [:]
        )
        #expect(owner.status == 0)
        let ownerIDs = owner.output.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(ownerIDs == [currentUIDValue, currentUIDValue])

        let substring = try run(
            executable: matcher,
            arguments: [consoleExecutable.path + "-shadow", currentUIDValue],
            environment: [:],
            timeout: 5
        )
        #expect(substring.status == 0)
        #expect(substring.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("latest local launcher includes direct Xcode products")
    func latestLocalLauncherIncludesXcodeProducts() throws {
        let source = try scriptSource("Scripts/open-latest-local-app.sh")

        #expect(source.contains(".build/xcode-*/Build/Products/*/\"$product.app\""))
        #expect(source.contains("Contents/Info.plist"))
        #expect(source.contains("Contents/MacOS/$product"))
        #expect(source.contains("setopt null_glob"))
    }

    @Test("full uninstall is explicit and refuses an active helper")
    func uninstallSafetyContract() throws {
        let script = repositoryRoot.appendingPathComponent("Scripts/uninstall.sh")
        let source = try String(contentsOf: script, encoding: .utf8)

        #expect(source.contains("--purge-managed-library"))
        #expect(source.contains("launchctl print system/dev.pxestudio.daemon"))
        #expect(source.contains("dnsmasq-process.json"))
        #expect(source.contains("http-process.json"))
        #expect(source.contains("windows-mounts"))
        #expect(source.contains("Refusing to purge managed data containing a symbolic link"))
        #expect(source.contains("Refusing to purge managed data containing a mounted filesystem"))
        #expect(source.contains("for process_uid_selector in -U -u"))
        #expect(source.contains("pgrep_status != 1"))
        #expect(source.contains("A live process still uses the _pxestudio numeric identity"))
        #expect(source.contains("Could not prove that the _pxestudio numeric identity has no live processes"))
        #expect(source.contains("Removed the locked _pxestudio user and group"))
        #expect(
            source.components(separatedBy: "pkgutil --forget \"$component_receipt\"").count == 3
        )

        let purgePreflight = try #require(
            source.range(of: "Refusing to purge an unexpected or non-root-owned support path")
        )
        let applicationMutation = try #require(
            source.range(of: "/bin/rm -rf -- \"$app_path\"")
        )
        #expect(purgePreflight.lowerBound < applicationMutation.lowerBound)
        let processIdentityPreflight = try #require(
            source.range(of: "for process_uid_selector in -U -u")
        )
        #expect(processIdentityPreflight.lowerBound < applicationMutation.lowerBound)
    }

    @Test("app and installer require the same positive integer build version")
    func releaseBuildNumberContract() throws {
        let buildApp = try scriptSource("Scripts/build-app.sh")
        let releaseSecurity = try scriptSource("Scripts/release-security.sh")

        let localBuild = try scriptSource("Scripts/build-local-helper-installer.sh")
        let distribution = try scriptSource("Scripts/distribution-config.zsh")
        for entry in [buildApp, localBuild] {
            #expect(entry.contains(#"source "$project_root/Scripts/distribution-config.zsh""#))
            #expect(entry.contains(#"ipxease_require_build_number "$build_number""#))
        }
        #expect(distribution.contains(#""$build" =~ '^[1-9][0-9]*$'"#))
        #expect(distribution.contains("18446744073709551615"))
        #expect(releaseSecurity.contains(#""$payload_build" =~ '^[1-9][0-9]*$'"#))
    }

    @Test("archive tooling preserves universal builds and falls back to arm64")
    func releaseArchiveArchitectureFallback() throws {
        let buildApp = try scriptSource("Scripts/build-app.sh")

        #expect(buildApp.contains("if ! archive_app; then"))
        let publisher = try scriptSource("Scripts/publish-update.sh")
        #expect(publisher.contains(#"ARCHS="arm64 x86_64" IPXEASE_REQUIRE_UNIVERSAL=1"#))
        #expect(buildApp.contains("IPXEASE_REQUIRE_UNIVERSAL"))
        #expect(buildApp.contains("Universal archive failed; retrying the supported arm64 archive lane."))
        #expect(buildApp.contains("build_settings[1]=\"ARCHS=$architectures\""))
        #expect(buildApp.contains("build_settings[2]=\"ONLY_ACTIVE_ARCH=YES\""))
        #expect(buildApp.contains("Refusing to remove an unexpected archive path"))
    }

    @Test("signed app builds reject a missing update channel before building")
    func signedBuildRequiresUpdateSecurityMaterial() throws {
        let script = repositoryRoot.appendingPathComponent("Scripts/build-app.sh")
        let result = try run(
            executable: script,
            arguments: [],
            environment: [
                "SIGN_IDENTITY": "Developer ID Application: Release Test",
                "SPARKLE_FEED_URL": "",
                "SPARKLE_PUBLIC_ED_KEY": "",
            ]
        )

        #expect(result.status == 64)
        #expect(result.output.contains("require SPARKLE_FEED_URL"))
    }

    @Test("appcast generation never creates a production private key")
    func appcastRequiresExistingPrivateKey() throws {
        let script = repositoryRoot.appendingPathComponent("Scripts/generate-appcast.sh")
        let result = try run(
            executable: script,
            arguments: [],
            environment: [
                "TEAM_ID": "ABCDE12345",
                "DOWNLOAD_URL_PREFIX": "https://updates.example.test/releases",
                "SPARKLE_PRIVATE_KEY_FILE": "",
            ]
        )

        #expect(result.status == 66)
        #expect(result.output.contains("never creates or exports"))
    }

    // The fixture payload already contains the application bundle.
    private static let componentInstallLocation = "/Applications"

    @Test("release promotion binds every artifact to the exact product and team")
    func releaseIdentityContract() throws {
        let helper = try scriptSource("Scripts/release-security.sh")
        let buildApp = try scriptSource("Scripts/build-app.sh")
        let notarizeApp = try scriptSource("Scripts/notarize.sh")
        let buildInstaller = try scriptSource("Scripts/build-installer.sh")
        let postinstall = try scriptSource("Scripts/Installer/postinstall")
        let notarizeInstaller = try scriptSource("Scripts/notarize-installer.sh")
        let appcast = try scriptSource("Scripts/generate-appcast.sh")

        #expect(helper.contains("pxe_expected_bundle_identifier=\"dev.pxestudio.app\""))
        #expect(helper.contains("TeamIdentifier=$team_id"))
        #expect(helper.contains("-R=\"$designated_requirement\""))
        #expect(helper.contains("pxe_verify_release_archive"))
        #expect(helper.contains("pxe_verify_package_contents"))
        #expect(buildApp.contains("pxe_require_team_id \"$team_id\""))
        #expect(buildApp.contains("pxe_verify_app_identity \"$archived_app\" \"$team_id\""))
        #expect(notarizeApp.components(separatedBy: "pxe_verify_app_identity").count == 3)
        #expect(buildInstaller.contains("pxe_verify_package_contents"))
        #expect(buildInstaller.contains("pre-notarization.sha256"))
        #expect(buildInstaller.contains("staged_app=\"$work_root/IPXease.app\""))
        #expect(buildInstaller.contains("--component \"$staged_app\""))
        #expect(buildInstaller.contains("--install-location \(Self.componentInstallLocation) "))
        #expect(postinstall.contains("app_path=\"\(Self.componentInstallLocation)/IPXease.app\""))
        #expect(!buildInstaller.contains("--component \"$app_bundle\""))
        #expect(postinstall.contains("expected_team_identifier=\"__PXE_STUDIO_TEAM_ID__\""))
        #expect(postinstall.contains("-R=\"$designated_requirement\""))
        #expect(postinstall.contains("find -P \"$app_path\" ! -user root"))
        #expect(postinstall.contains("-perm -020 -o -perm -002"))
        #expect(notarizeInstaller.components(separatedBy: "pxe_verify_package_contents").count == 3)
        #expect(notarizeInstaller.contains("pre-notarization.sha256"))
        #expect(notarizeInstaller.contains("package_path=\"${package_path:A}\""))
        #expect(notarizeInstaller.contains("input_hash_file=\"${input_hash_file:A}\""))
        #expect(appcast.contains("pxe_verify_release_archive"))
        #expect(appcast.contains("pxe_stage_immutable_release_archive"))
        #expect(!appcast.contains("/bin/ln \"$release_archive\""))
        #expect(helper.contains("pxe_verify_installer_scripts"))
        #expect(helper.contains("pxe_verify_installer_versions"))
        #expect(helper.contains("pxe_verify_appcast_signatures"))
        #expect(helper.contains("namespace-uri()=\"http://www.andymatuschak.org/xml-namespaces/sparkle\""))
        #expect(appcast.contains("pxe_verify_appcast_signatures"))
    }

    @Test("local helper packaging is an explicit, isolated exact-pair lane")
    func localHelperPackagingContract() throws {
        let localBuild = try scriptSource("Scripts/build-local-helper-installer.sh")
        let localPostinstall = try scriptSource("Scripts/LocalInstaller/postinstall")
        let localComponentsURL = repositoryRoot.appendingPathComponent(
            "Scripts/LocalInstaller/components.plist"
        )
        let releaseBuild = try scriptSource("Scripts/build-app.sh")
        let releaseInstaller = try scriptSource("Scripts/build-installer.sh")
        let uninstall = try scriptSource("Scripts/uninstall.sh")
        let appEntitlements = try PropertyListSerialization.propertyList(
            from: try Data(contentsOf: repositoryRoot.appendingPathComponent("Resources/App/PXEStudioLocalAdHoc.entitlements")),
            options: [],
            format: nil
        ) as? [String: Any]
        let helperEntitlements = try PropertyListSerialization.propertyList(
            from: try Data(contentsOf: repositoryRoot.appendingPathComponent("Resources/Helper/PXEStudioDaemonLocalAdHoc.entitlements")),
            options: [],
            format: nil
        ) as? [String: Any]
        let localComponents = try PropertyListSerialization.propertyList(
            from: try Data(contentsOf: localComponentsURL),
            options: [],
            format: nil
        ) as? [[String: Any]]

        #expect(localBuild.contains("CODE_SIGN_IDENTITY=-"))
        #expect(localBuild.contains("AD_HOC_CODE_SIGNING_ALLOWED=YES"))
        #expect(localBuild.contains("PXEStudioLocalAdHoc.entitlements"))
        #expect(localBuild.contains("PXEStudioDaemonLocalAdHoc.entitlements"))
        #expect(localBuild.contains("peer-pair.plist"))
        #expect(localBuild.contains("applicationCDHashesByArchitecture.arm64"))
        #expect(localBuild.contains("helperCDHashesByArchitecture.x86_64"))
        #expect(localBuild.contains("--all-architectures"))
        #expect(localBuild.contains("--component-plist"))
        #expect(localBuild.contains("dev.pxestudio.local-helper.component"))
        #expect(localBuild.contains("No Developer ID, notarization, Gatekeeper"))
        #expect(localBuild.contains("MARKETING_VERSION=\"$marketing_version\" CURRENT_PROJECT_VERSION=\"$build_number\""))
        #expect(localBuild.contains("archived_marketing_version="))
        #expect(localBuild.contains("archived_build_number="))
        #expect(localBuild.contains("The local app identity does not match the requested package version."))
        #expect(localBuild.contains("/usr/bin/xcode-select -p"))
        #expect(localBuild.contains("mktemp -d /private/tmp/pxease-local-helper.XXXXXX"))
        #expect(localBuild.contains(#"-n "$staging_identity" && -d "$staging_root" && ! -L "$staging_root""#))
        #expect(localBuild.contains(#"-n "$package_publish_identity" && -d "$package_publish_root""#))
        #expect(localBuild.contains("Refusing to remove unverified local-helper staging path"))
        #expect(localBuild.contains("Refusing to remove unverified package publication staging"))
        #expect(!localBuild.contains("STAGING_ROOT"))
        #expect(!localBuild.contains("$output_root/.local-helper-build"))
        #expect(!localBuild.contains("DEVELOPER_DIR:-/Applications/Xcode-beta.app"))
        #expect(!releaseBuild.contains("PXEStudioLocalAdHoc"))
        #expect(releaseBuild.contains("/usr/bin/xcode-select -p"))
        #expect(!releaseBuild.contains("/Applications/Xcode-beta.app/Contents/Developer"))
        #expect(!releaseBuild.contains("disable-library-validation"))
        #expect(!releaseInstaller.contains("local-helper"))

        #expect(localPostinstall.contains("pair_root=\"/Library/Application Support/PXEase\""))
        #expect(localPostinstall.contains("pair_path=\"$pair_root/peer-pair.plist\""))
        #expect(localPostinstall.contains("/usr/bin/codesign --verify --deep --strict"))
        #expect(localPostinstall.contains("Signature=adhoc"))
        #expect(localPostinstall.contains("TeamIdentifier=not set"))
        #expect(localPostinstall.contains("helper-help"))
        #expect(localPostinstall.contains("validate_cdhash_dictionary_shape"))
        #expect(localPostinstall.contains("--all-architectures -R="))
        #expect(localComponents?.count == 1)
        #expect(localComponents?.first?["BundleIsVersionChecked"] as? Bool == false)
        #expect(localComponents?.first?["BundleOverwriteAction"] as? String == "upgrade")
        #expect(uninstall.contains("local_pair_root=\"/Library/Application Support/PXEase\""))
        #expect(uninstall.contains("local_component_receipt=\"dev.pxestudio.local-helper.component\""))
        #expect(appEntitlements?["com.apple.security.cs.disable-library-validation"] as? Bool == true)
        #expect(helperEntitlements?["com.apple.security.cs.disable-library-validation"] as? Bool == true)
    }

    @Test("release cleanup traps terminate on signals")
    func releaseCleanupSignalContract() throws {
        let scripts = [
            "Scripts/build-app.sh",
            "Scripts/notarize.sh",
            "Scripts/build-installer.sh",
            "Scripts/notarize-installer.sh",
            "Scripts/generate-appcast.sh",
        ]

        for script in scripts {
            let source = try scriptSource(script)
            #expect(source.contains("trap cleanup EXIT"), Comment(rawValue: script))
            #expect(source.contains("trap 'exit 129' HUP"), Comment(rawValue: script))
            #expect(source.contains("trap 'exit 130' INT"), Comment(rawValue: script))
            #expect(source.contains("trap 'exit 143' TERM"), Comment(rawValue: script))
            #expect(!source.contains("trap cleanup EXIT HUP INT TERM"), Comment(rawValue: script))
        }
    }

    @Test("expanded installer packages require the exact rendered lifecycle scripts")
    func installerScriptContentContract() throws {
        let fixtureRoot = try temporaryDirectory(named: "installer-script-contract")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let packagePayload = fixtureRoot.appendingPathComponent("Payload")
        let packagedScripts = fixtureRoot.appendingPathComponent("Scripts")
        try FileManager.default.createDirectory(at: packagePayload, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: packagedScripts, withIntermediateDirectories: true)
        let fixtureApp = packagePayload.appendingPathComponent("IPXease.app")
        let fixtureContents = fixtureApp.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: fixtureContents, withIntermediateDirectories: true)
        let fixtureInfo = fixtureContents.appendingPathComponent("Info.plist")
        func writeReaderSchema(_ element: String?) throws {
            let schema = element.map { "<key>IPXeaseCatalogSchemaVersion</key>" + $0 } ?? ""
            try """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>dev.pxestudio.app</string>
            <key>CFBundleVersion</key><string>1</string>
            <key>CFBundleShortVersionString</key><string>0.1.0</string>
            \(schema)</dict></plist>
            """.write(to: fixtureInfo, atomically: true, encoding: .utf8)
        }
        try writeReaderSchema("<integer>25</integer>")

        let expectedScripts = repositoryRoot.appendingPathComponent("Scripts/Installer")
        let packagedPreinstall = packagedScripts.appendingPathComponent("preinstall")
        let packagedPostinstall = packagedScripts.appendingPathComponent("postinstall")
        for companion in ["product-migration.zsh", "rollback-product-rename.sh", "installed-product.zsh"] {
            let packaged = packagedScripts.appendingPathComponent(companion)
            try FileManager.default.copyItem(at: expectedScripts.deletingLastPathComponent().appendingPathComponent(companion), to: packaged)
            try setExecutable(packaged)
        }
        // This fixture exercises expanded lifecycle bytes and payload metadata.
        // Only native identity admission is overridden; the inert native fixture
        // is hashed but never executed. This is not signed-package qualification.
        let fixtureNative = packagedScripts.appendingPathComponent("product-migration-native")
        let fixtureNativeBytes = Data("inert native signed-byte stand-in\n".utf8)
        try fixtureNativeBytes.write(to: fixtureNative)
        try setExecutable(fixtureNative)
        let nativeDigest = try sha256(fixtureNative)
        let renderedPreinstall = try String(contentsOf: expectedScripts.appendingPathComponent("preinstall"), encoding: .utf8)
            .replacingOccurrences(of: "__PXE_STUDIO_TEAM_ID__", with: "ABCDE12345")
            .replacingOccurrences(of: "__IPXEASE_RELEASE_BUILD__", with: "1")
            .replacingOccurrences(of: "__IPXEASE_CATALOG_SCHEMA_VERSION__", with: "25")
            .replacingOccurrences(of: "__IPXEASE_MIGRATION_NATIVE_SHA256__", with: nativeDigest)
        try renderedPreinstall.write(to: packagedPreinstall, atomically: true, encoding: .utf8)
        let scriptAdmissionCommand = #"source "$1"; pxe_verify_migration_native_identity() { [[ -f "$1" && ! -L "$1" && -x "$1" ]]; }; pxe_verify_installer_scripts "$2" "$3" "$4" "$2/Payload/IPXease.app""#

        let renderedPostinstall = try String(
            contentsOf: expectedScripts.appendingPathComponent("postinstall"),
            encoding: .utf8
        ).replacingOccurrences(of: "__PXE_STUDIO_TEAM_ID__", with: "ABCDE12345")
        try renderedPostinstall.write(to: packagedPostinstall, atomically: true, encoding: .utf8)
        try setExecutable(packagedPreinstall)
        try setExecutable(packagedPostinstall)

        let exactPackage = fixtureRoot.appendingPathComponent("exact.pkg")
        let exactExpansion = fixtureRoot.appendingPathComponent("exact-expanded")
        try buildAndExpandComponentPackage(
            payload: packagePayload,
            scripts: packagedScripts,
            package: exactPackage,
            expansion: exactExpansion
        )
        let exact = try runReleaseSecurity(
            command: scriptAdmissionCommand,
            arguments: [exactExpansion.path, "ABCDE12345", expectedScripts.path]
        )
        #expect(exact.status == 0, Comment(rawValue: exact.output))

        func expandedAdmission(_ name: String) throws -> (status: Int32, output: String) {
            let package = fixtureRoot.appendingPathComponent("\(name).pkg")
            let expansion = fixtureRoot.appendingPathComponent("\(name)-expanded")
            try buildAndExpandComponentPackage(
                payload: packagePayload, scripts: packagedScripts,
                package: package, expansion: expansion
            )
            return try runReleaseSecurity(
                command: scriptAdmissionCommand,
                arguments: [expansion.path, "ABCDE12345", expectedScripts.path]
            )
        }
        let invalidSchemas: [(String, String?)] = [
            ("missing-schema", nil),
            ("string-schema", "<string>25</string>"),
            ("boolean-schema", "<true/>"),
            ("real-schema", "<real>25.0</real>"),
            ("zero-schema", "<integer>0</integer>"),
            ("negative-schema", "<integer>-1</integer>"),
            ("overflow-schema", "<integer>2147483648</integer>"),
        ]
        for (name, element) in invalidSchemas {
            try writeReaderSchema(element)
            let invalid = try expandedAdmission(name)
            #expect(invalid.status == 65, Comment(rawValue: name + ": " + invalid.output))
            #expect(invalid.output.contains("no valid integer IPXeaseCatalogSchemaVersion"))
        }
        try writeReaderSchema("<integer>26</integer>")
        let mismatchedReader = try expandedAdmission("different-reader")
        #expect(mismatchedReader.status == 65)
        #expect(mismatchedReader.output.contains("preinstall script does not match"))
        try writeReaderSchema("<integer>25</integer>")

        try renderedPreinstall.replacingOccurrences(of: "incoming_release_build='1'", with: "incoming_release_build='2'")
            .write(to: packagedPreinstall, atomically: true, encoding: .utf8)
        try setExecutable(packagedPreinstall)
        let mismatchedBuild = try expandedAdmission("different-build")
        #expect(mismatchedBuild.status == 65)
        #expect(mismatchedBuild.output.contains("preinstall script does not match"))
        try renderedPreinstall.write(to: packagedPreinstall, atomically: true, encoding: .utf8)
        try setExecutable(packagedPreinstall)

        try Data("substituted native bytes\n".utf8).write(to: fixtureNative)
        try setExecutable(fixtureNative)
        let substitutedNative = try expandedAdmission("substituted-native")
        #expect(substitutedNative.status == 65)
        #expect(substitutedNative.output.contains("preinstall script does not match"))
        try fixtureNativeBytes.write(to: fixtureNative)
        try setExecutable(fixtureNative)

        try renderedPreinstall.replacingOccurrences(of: nativeDigest, with: String(repeating: "0", count: 64))
            .write(to: packagedPreinstall, atomically: true, encoding: .utf8)
        try setExecutable(packagedPreinstall)
        let differentPin = try expandedAdmission("different-native-pin")
        #expect(differentPin.status == 65)
        #expect(differentPin.output.contains("preinstall script does not match"))
        try renderedPreinstall.write(to: packagedPreinstall, atomically: true, encoding: .utf8)
        try setExecutable(packagedPreinstall)

        try (renderedPostinstall + "\n# unexpected package mutation\n")
            .write(to: packagedPostinstall, atomically: true, encoding: .utf8)
        try setExecutable(packagedPostinstall)
        let mutatedPackage = fixtureRoot.appendingPathComponent("mutated.pkg")
        let mutatedExpansion = fixtureRoot.appendingPathComponent("mutated-expanded")
        try buildAndExpandComponentPackage(
            payload: packagePayload,
            scripts: packagedScripts,
            package: mutatedPackage,
            expansion: mutatedExpansion
        )
        let mutated = try runReleaseSecurity(
            command: scriptAdmissionCommand,
            arguments: [mutatedExpansion.path, "ABCDE12345", expectedScripts.path]
        )
        #expect(mutated.status == 65)
        #expect(mutated.output.contains("postinstall script does not match"))

        try renderedPostinstall.write(to: packagedPostinstall, atomically: true, encoding: .utf8)
        try setExecutable(packagedPostinstall)
        try Data("unexpected".utf8).write(to: packagedScripts.appendingPathComponent("extra-script"))
        try setExecutable(packagedScripts.appendingPathComponent("extra-script"))
        let extraPackage = fixtureRoot.appendingPathComponent("extra.pkg")
        let extraExpansion = fixtureRoot.appendingPathComponent("extra-expanded")
        try buildAndExpandComponentPackage(
            payload: packagePayload,
            scripts: packagedScripts,
            package: extraPackage,
            expansion: extraExpansion
        )
        let extra = try runReleaseSecurity(
            command: scriptAdmissionCommand,
            arguments: [extraExpansion.path, "ABCDE12345", expectedScripts.path]
        )
        #expect(extra.status == 65)
        #expect(extra.output.contains("unexpected lifecycle script content"))
    }

    @Test("installer payload BOM permits only the app and pkgbuild AppleDouble metadata")
    func installerPayloadBOMContract() throws {
        let fixtureRoot = try temporaryDirectory(named: "installer-bom-contract")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let validPayload = fixtureRoot.appendingPathComponent("valid-payload")
        let invalidPayload = fixtureRoot.appendingPathComponent("invalid-payload")
        let validBOM = fixtureRoot.appendingPathComponent("valid.bom")
        let invalidBOM = fixtureRoot.appendingPathComponent("invalid.bom")

        for payload in [validPayload, invalidPayload] {
            let appContents = payload.appendingPathComponent("PXE Studio.app/Contents")
            try FileManager.default.createDirectory(at: appContents, withIntermediateDirectories: true)
            try Data("payload".utf8).write(to: appContents.appendingPathComponent("Info.plist"))
            try Data("apple-double".utf8).write(
                to: payload.appendingPathComponent("._PXE Studio.app")
            )
        }
        try FileManager.default.createDirectory(
            at: invalidPayload.appendingPathComponent("outside-directory"),
            withIntermediateDirectories: false
        )
        for (payload, bom) in [(validPayload, validBOM), (invalidPayload, invalidBOM)] {
            let result = try run(
                executable: URL(fileURLWithPath: "/usr/bin/mkbom"),
                arguments: [payload.path, bom.path],
                environment: [:]
            )
            #expect(result.status == 0, Comment(rawValue: result.output))
        }

        let command = #"source "$1"; pxe_verify_payload_bom "$2""#
        let valid = try runReleaseSecurity(command: command, arguments: [validBOM.path])
        #expect(valid.status == 0, Comment(rawValue: valid.output))
        let invalid = try runReleaseSecurity(command: command, arguments: [invalidBOM.path])
        #expect(invalid.status == 65)
        #expect(invalid.output.contains("payload outside the IPXease application payload"))
    }

    @Test("release archive staging makes a digest-bound private copy")
    func releaseArchiveStagingIsolation() throws {
        let fixtureRoot = try temporaryDirectory(named: "release-archive-staging")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let source = fixtureRoot.appendingPathComponent("source.zip")
        let staged = fixtureRoot.appendingPathComponent("private/staged.zip")
        try FileManager.default.createDirectory(
            at: staged.deletingLastPathComponent(),
            withIntermediateDirectories: false
        )
        let trusted = Data("trusted-release-bytes".utf8)
        try trusted.write(to: source)
        let digest = try sha256(source)

        let result = try runReleaseSecurity(
            command: #"source "$1"; pxe_stage_immutable_release_archive "$2" "$3" "$4""#,
            arguments: [source.path, staged.path, digest]
        )
        #expect(result.status == 0, Comment(rawValue: result.output))

        try Data("replaced-source-bytes".utf8).write(to: source)
        #expect(try Data(contentsOf: staged) == trusted)
        let attributes = try FileManager.default.attributesOfItem(atPath: staged.path)
        #expect((attributes[.referenceCount] as? NSNumber)?.intValue == 1)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o400)
    }

    @Test("installer metadata is bound to the payload build")
    func installerVersionBinding() throws {
        let fixtureRoot = try temporaryDirectory(named: "installer-version-binding")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let distribution = fixtureRoot.appendingPathComponent("Distribution")
        let packageInfo = fixtureRoot.appendingPathComponent("PackageInfo")
        let payload = fixtureRoot.appendingPathComponent("Payload/PXE Studio.app")
        try FileManager.default.createDirectory(
            at: payload.appendingPathComponent("Contents"),
            withIntermediateDirectories: true
        )
        try """
        <?xml version="1.0" encoding="utf-8"?>
        <installer-gui-script><product id="dev.pxestudio.installer" version="42"/></installer-gui-script>
        """.write(to: distribution, atomically: true, encoding: .utf8)
        try """
        <?xml version="1.0" encoding="utf-8"?>
        <pkg-info identifier="dev.pxestudio.app.component" version="42"/>
        """.write(to: packageInfo, atomically: true, encoding: .utf8)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "dev.pxestudio.app",
            "CFBundleShortVersionString": "1.2.3",
            "CFBundleVersion": "42",
        ]
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: 0
        )
        try plistData.write(to: payload.appendingPathComponent("Contents/Info.plist"))

        let command = #"source "$1"; pxe_verify_installer_versions "$2" "$3" "$4""#
        let accepted = try runReleaseSecurity(
            command: command,
            arguments: [distribution.path, packageInfo.path, payload.path]
        )
        #expect(accepted.status == 0, Comment(rawValue: accepted.output))

        try """
        <?xml version="1.0" encoding="utf-8"?>
        <pkg-info identifier="dev.pxestudio.app.component" version="41"/>
        """.write(to: packageInfo, atomically: true, encoding: .utf8)
        let rejected = try runReleaseSecurity(
            command: command,
            arguments: [distribution.path, packageInfo.path, payload.path]
        )
        #expect(rejected.status == 65)
        #expect(rejected.output.contains("do not identify the same IPXease build"))
    }

    @Test("package signature inspection failures are rejected explicitly")
    func packageSignatureInspectionFailure() throws {
        let fixtureRoot = try temporaryDirectory(named: "package-signature-failure")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let invalidPackage = fixtureRoot.appendingPathComponent("invalid.pkg")
        try Data("not a package".utf8).write(to: invalidPackage)

        let result = try runReleaseSecurity(
            command: #"source "$1"; pxe_verify_package_signature "$2" "$3""#,
            arguments: [invalidPackage.path, "ABCDE12345"]
        )
        #expect(result.status == 65)
        #expect(result.output.contains("signature inspection failed"))
    }

    @Test("appcast validation rejects unsigned and wrong-namespace enclosures")
    func appcastSignatureCompleteness() throws {
        let fixtureRoot = try temporaryDirectory(named: "appcast-signatures")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let validAppcast = fixtureRoot.appendingPathComponent("valid.xml")
        let mixedAppcast = fixtureRoot.appendingPathComponent("mixed.xml")
        let wrongNamespaceAppcast = fixtureRoot.appendingPathComponent("wrong-namespace.xml")
        let prefix = """
        <?xml version="1.0" encoding="utf-8"?>
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"
             xmlns:other="https://example.test/not-sparkle">
          <channel>
        """
        let suffix = """
          </channel>
        </rss>
        """
        try (prefix + """
          <item><enclosure url="https://example.test/1.zip" sparkle:edSignature="signature-one"/></item>
          <item><enclosure url="https://example.test/2.zip" sparkle:edSignature="signature-two"/></item>
        """ + suffix).write(to: validAppcast, atomically: true, encoding: .utf8)
        try (prefix + """
          <item><enclosure url="https://example.test/1.zip" sparkle:edSignature="signature-one"/></item>
          <item><enclosure url="https://example.test/2.zip"/></item>
        """ + suffix).write(to: mixedAppcast, atomically: true, encoding: .utf8)
        try (prefix + """
          <item><enclosure url="https://example.test/1.zip" sparkle:edSignature="signature-one"/></item>
          <item><enclosure url="https://example.test/2.zip" other:edSignature="not-a-sparkle-signature"/></item>
        """ + suffix).write(to: wrongNamespaceAppcast, atomically: true, encoding: .utf8)

        let command = #"source "$1"; pxe_verify_appcast_signatures "$2" "$3""#
        let valid = try runReleaseSecurity(
            command: command,
            arguments: [validAppcast.path, "2"]
        )
        #expect(valid.status == 0, Comment(rawValue: valid.output))
        for invalidFixture in [mixedAppcast, wrongNamespaceAppcast] {
            let invalid = try runReleaseSecurity(
                command: command,
                arguments: [invalidFixture.path, "2"]
            )
            #expect(invalid.status == 65)
            #expect(invalid.output.contains("every release archive"))
        }
    }

    @Test("release ZIP validation rejects traversal and case-colliding entries")
    func releaseArchiveStructureContract() throws {
        let fixtureRoot = try temporaryDirectory(named: "release-archive-structure")
        defer { try? FileManager.default.removeItem(at: fixtureRoot) }
        let validArchive = fixtureRoot.appendingPathComponent("valid.zip")
        let modernArchive = fixtureRoot.appendingPathComponent("modern.zip")
        let mixedArchive = fixtureRoot.appendingPathComponent("mixed.zip")
        let traversalArchive = fixtureRoot.appendingPathComponent("traversal.zip")
        let collisionArchive = fixtureRoot.appendingPathComponent("collision.zip")
        try writeStoredZip(
            entries: [
                ("PXE Studio.app/Contents/Info.plist", Data("plist".utf8)),
                ("PXE Studio.app/Contents/MacOS/PXE Studio", Data("binary".utf8)),
            ],
            to: validArchive
        )
        try writeStoredZip(entries: [
            ("IPXease.app/Contents/Info.plist", Data("plist".utf8)),
            ("IPXease.app/Contents/MacOS/IPXease", Data("binary".utf8)),
        ], to: modernArchive)
        try writeStoredZip(entries: [
            ("IPXease.app/Contents/Info.plist", Data("modern".utf8)),
            ("PXE Studio.app/Contents/Info.plist", Data("previous".utf8)),
        ], to: mixedArchive)
        try writeStoredZip(
            entries: [
                ("PXE Studio.app/Contents/../escape", Data("escape".utf8)),
            ],
            to: traversalArchive
        )
        try writeStoredZip(
            entries: [
                ("PXE Studio.app/Contents/Resource", Data("one".utf8)),
                ("PXE Studio.app/Contents/resource", Data("two".utf8)),
            ],
            to: collisionArchive
        )

        let command = #"source "$1"; pxe_verify_release_archive_structure "$2""#
        let valid = try runReleaseSecurity(command: command, arguments: [validArchive.path])
        #expect(valid.status == 0, Comment(rawValue: valid.output))
        let modern = try runReleaseSecurity(command: command, arguments: [modernArchive.path])
        #expect(modern.status == 0, Comment(rawValue: modern.output))
        let mixed = try runReleaseSecurity(command: command, arguments: [mixedArchive.path])
        #expect(mixed.status == 65, Comment(rawValue: mixed.output))

        let traversal = try runReleaseSecurity(command: command, arguments: [traversalArchive.path])
        #expect(traversal.status == 65)
        #expect(traversal.output.contains("unsafe path"))

        let collision = try runReleaseSecurity(command: command, arguments: [collisionArchive.path])
        #expect(collision.status == 65)
        #expect(collision.output.contains("case-colliding path"))
    }

    @Test("signed release entrypoints reject an unpinned team before artifact use")
    func releaseEntryPointsRequireTeamIdentity() throws {
        let script = repositoryRoot.appendingPathComponent("Scripts/build-installer.sh")
        let result = try run(
            executable: script,
            arguments: [],
            environment: [
                "TEAM_ID": "",
                "INSTALLER_SIGN_IDENTITY": "Developer ID Installer: Release Test",
            ]
        )

        #expect(result.status == 64)
        #expect(result.output.contains("TEAM_ID must be the exact"))
    }

    @Test("the installer provisions a unique locked service identity")
    func installerIdentityContract() throws {
        let script = repositoryRoot.appendingPathComponent("Scripts/Installer/preinstall")
        let source = try String(contentsOf: script, encoding: .utf8)

        #expect(source.contains("for candidate in {499..200}"))
        #expect(source.contains("NFSHomeDirectory \"/var/empty\""))
        #expect(source.contains("UserShell \"/usr/bin/false\""))
        #expect(source.contains("IsHidden \"1\""))
        #expect(source.contains("The _pxestudio numeric identity is not unique"))
        #expect(source.contains("has supplementary groups"))
        #expect(source.contains("dscl . -search /Groups GroupMembership"))
        #expect(!source.contains("id -G \"$service_name\""))
    }

    private var repositoryRoot: URL {
#if SWIFT_PACKAGE
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
#else
        Bundle(for: ReleaseToolingBundleAnchor.self)
            .resourceURL!
            .appendingPathComponent("ReleaseToolingFixtures")
#endif
    }

    private func scriptSource(_ relativePath: String) throws -> String {
        try String(
            contentsOf: repositoryRoot.appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }

    private func temporaryDirectory(named name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEStudio-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    private func setExecutable(_ file: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o755))],
            ofItemAtPath: file.path
        )
    }

    private func sha256(_ file: URL) throws -> String {
        let result = try run(
            executable: URL(fileURLWithPath: "/usr/bin/shasum"),
            arguments: ["-a", "256", file.path],
            environment: [:]
        )
        guard result.status == 0, let digest = result.output.split(separator: " ").first else {
            throw ReleaseToolingFixtureError.commandFailed(result.output)
        }
        return String(digest)
    }

    private func runReleaseSecurity(
        command: String,
        arguments: [String]
    ) throws -> (status: Int32, output: String) {
        let helper = repositoryRoot.appendingPathComponent("Scripts/release-security.sh")
        return try run(
            executable: URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-c", command, "pxe-release-test", helper.path] + arguments,
            environment: [:]
        )
    }

    private func buildAndExpandComponentPackage(
        payload: URL,
        scripts: URL,
        package: URL,
        expansion: URL
    ) throws {
        let build = try run(
            executable: URL(fileURLWithPath: "/usr/bin/pkgbuild"),
            arguments: [
                "--root", payload.path,
                "--install-location", Self.componentInstallLocation,
                "--identifier", "dev.pxestudio.test.component",
                "--version", "1",
                "--scripts", scripts.path,
                package.path,
            ],
            environment: [:]
        )
        guard build.status == 0 else {
            throw ReleaseToolingFixtureError.commandFailed(build.output)
        }
        let expand = try run(
            executable: URL(fileURLWithPath: "/usr/sbin/pkgutil"),
            arguments: ["--expand-full", package.path, expansion.path],
            environment: [:]
        )
        guard expand.status == 0 else {
            throw ReleaseToolingFixtureError.commandFailed(expand.output)
        }
    }

    private func writeStoredZip(entries: [(name: String, contents: Data)], to outputURL: URL) throws {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let name = Data(entry.name.utf8)
            let contents = entry.contents
            let checksum = crc32(contents)
            let localOffset = UInt32(archive.count)

            archive.appendLittleEndian(UInt32(0x04034b50))
            archive.appendLittleEndian(UInt16(20))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(UInt16(0))
            archive.appendLittleEndian(checksum)
            archive.appendLittleEndian(UInt32(contents.count))
            archive.appendLittleEndian(UInt32(contents.count))
            archive.appendLittleEndian(UInt16(name.count))
            archive.appendLittleEndian(UInt16(0))
            archive.append(name)
            archive.append(contents)

            centralDirectory.appendLittleEndian(UInt32(0x02014b50))
            centralDirectory.appendLittleEndian(UInt16(20))
            centralDirectory.appendLittleEndian(UInt16(20))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(checksum)
            centralDirectory.appendLittleEndian(UInt32(contents.count))
            centralDirectory.appendLittleEndian(UInt32(contents.count))
            centralDirectory.appendLittleEndian(UInt16(name.count))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt16(0))
            centralDirectory.appendLittleEndian(UInt32(0))
            centralDirectory.appendLittleEndian(localOffset)
            centralDirectory.append(name)
        }

        let centralOffset = UInt32(archive.count)
        archive.append(centralDirectory)
        archive.appendLittleEndian(UInt32(0x06054b50))
        archive.appendLittleEndian(UInt16(0))
        archive.appendLittleEndian(UInt16(0))
        archive.appendLittleEndian(UInt16(entries.count))
        archive.appendLittleEndian(UInt16(entries.count))
        archive.appendLittleEndian(UInt32(centralDirectory.count))
        archive.appendLittleEndian(centralOffset)
        archive.appendLittleEndian(UInt16(0))
        try archive.write(to: outputURL, options: .atomic)
    }

    private func crc32(_ data: Data) -> UInt32 {
        var result = UInt32.max
        for byte in data {
            result ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(result & 1))
                result = (result >> 1) ^ (0xEDB88320 & mask)
            }
        }
        return ~result
    }

    private func run(
        executable: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval? = nil
    ) throws -> (status: Int32, output: String) {
        let process = Process()
        // Keep child output off an undrained Pipe. A release script can emit
        // enough diagnostics to fill the pipe buffer before waitUntilExit(),
        // which deadlocks the child and makes the whole ReleaseTooling suite
        // look hung. The temporary file also preserves the complete combined
        // output for the caller's assertion and diagnostics.
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEStudio-release-tooling-\(UUID().uuidString).log")
        try Data().write(to: outputURL, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: outputURL) }
        let output = try FileHandle(forWritingTo: outputURL)
        defer { try? output.close() }
        process.executableURL = executable
        process.arguments = arguments
        // The Swift Testing host runs inside the app container. Resolving the
        // repository as its cwd can block zsh while macOS resolves the path;
        // all callers pass absolute paths, so a neutral cwd is sufficient.
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        var inheritedEnvironment = ProcessInfo.processInfo.environment
        let standardToolDirectories = ["/opt/homebrew/bin", "/usr/local/bin"]
            .filter { FileManager.default.isExecutableFile(atPath: $0) }
        if !standardToolDirectories.isEmpty {
            let inheritedPath = inheritedEnvironment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            inheritedEnvironment["PATH"] = (standardToolDirectories + [inheritedPath])
                .joined(separator: ":")
        }
        process.environment = inheritedEnvironment.merging(environment) { _, override in override }
        process.standardOutput = output
        process.standardError = output
        try process.run()
        if let timeout {
            let deadline = Date().addingTimeInterval(timeout)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            if process.isRunning {
                process.terminate()
                process.waitUntilExit()
                throw ReleaseToolingFixtureError.commandTimedOut(executable.path)
            }
        } else {
            process.waitUntilExit()
        }
        let data = try Data(contentsOf: outputURL)
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

private final class ReleaseToolingBundleAnchor: NSObject {}

private enum ReleaseToolingFixtureError: Error {
    case commandFailed(String)
    case commandTimedOut(String)
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { bytes in
            append(contentsOf: bytes)
        }
    }
}
