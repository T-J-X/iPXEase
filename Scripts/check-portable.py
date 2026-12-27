#!/usr/bin/env python3
"""Test domain code and inert release fixtures without building or starting the app."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "Tools/PortableChecks"
# All other integration tests stay behind the macOS gate. Select names explicitly
# so a new installer, signing, network or GUI test cannot run by accident.
RELEASE_TESTS = (
    "scriptsParse",
    "uiTestEntitlementsContract",
    "productionEntitlementsContract",
    "swift64QualificationDiagnosticsContract",
    "phase0CaptureOwnershipContract",
    "installedQualificationBundleContract",
    "q0ProductTransactionContract",
    "preQEMUOrderVerifierExecutes",
    "appOrderVerifierExecutes",
    "preQEMUPublicationVerifierExecutes",
    "preQEMUProxyExecutableVerifierExecutes",
    "qualificationCaptureMiniTFTPReceiptContract",
    "existingServerWindowsRunnerContract",
    "protectedSMBLocalSetupContract",
    "q0ManifestWriterIsFailClosed",
    "latestLocalLauncherIncludesXcodeProducts",
    "uninstallSafetyContract",
    "releaseBuildNumberContract",
    "releaseArchiveArchitectureFallback",
    "releaseIdentityContract",
    "localHelperPackagingContract",
    "releaseCleanupSignalContract",
    "releaseArchiveStructureContract",
    "installerIdentityContract",
)


DISTRIBUTION_TESTS = (
    "coreDistributionScriptsParse",
    "newDistributionScriptsSyntaxContract",
    "releaseScriptTrapAndSafetyDisciplines",
    "caskRejectsInvalidArtifacts",
    "publisherDryRunContracts",
    "publisherRefusesUnsafeInputs",
    "keySetupRejectsImplicitWrites",
    "localInstallerFailureStopsPublisher",
)


# One unrelated test can keep a target green when a critical file goes
# missing or a regression is skipped. Check the Swift Testing identifiers,
# not a total that changes each time another test is added.
REQUIRED_CASES = {
    "core": {
        ("PXECoreTests.DownloadProviderTests", "fractionalUserTrustTime()"),
        ("PXECoreTests", "wholeTransferRates()"),
        ("PXECoreTests", "legacyTelemetryIsNotTrustedAsZero()"),
        ("PXECoreTests.ServiceEventPageBoundsTests", "cursorBoundaries()"),
        ("PXECoreTests.ServiceEventPageBoundsTests", "discontinuity()"),
    },
    "service": {
        ("PXEServiceKitTests.BundledRuntimeManifestTests", "recordedBindings()"),
        ("PXEServiceKitTests.BundledRuntimeManifestTests", "ambiguousWireInput()"),
        ("PXEServiceKitTests.BundledRuntimeManifestTests", "provenanceChanges()"),
        ("PXEServiceKitTests.BundledRuntimeManifestTests", "rolePaths()"),
        ("PXEServiceKitTests.BundledRuntimeManifestTests", "malformedPins()"),
        ("PXEServiceKitTests.DataRootMigrationContractTests", "schemaOneEmptyEvidenceFailsClosed()"),
        ("PXEServiceKitTests.CatalogMigrationTests", "attachmentRollbackAndRetry()"),
        ("PXEServiceKitTests.CatalogMigrationTests", "orphanedObservation()"),
        ("PXEServiceKitTests.CatalogMigrationTests", "unsupportedInventory()"),
        ("PXEServiceKitTests.CatalogMigrationTests", "unverifiedProvider()"),
        ("PXEServiceKitTests.CatalogMigrationTests", "unendedSessionInWAL()"),
        ("PXEServiceKitTests.CatalogMigrationTests", "sessionCatalogPaths()"),
        ("PXEServiceKitTests.DownloadCheckpointTests", "transferHeaders()"),
        ("PXEServiceKitTests.DownloadCheckpointTests", "directIdentity()"),
        ("PXEServiceKitTests.DownloadCheckpointTests", "partialCheckpoint()"),
        ("PXEServiceKitTests.DownloadCheckpointTests", "controlFence()"),
        ("PXEServiceKitTests.DownloadCheckpointTests", "controlDuringWrite(committed:)"),
        ("PXEServiceKitTests.DownloadCheckpointTests", "writingDuringControl()"),
        ("PXEServiceKitTests.DownloadDestinationTests", "privateCreationAndResume()"),
        ("PXEServiceKitTests.DownloadDestinationTests", "missingResumeTarget()"),
        ("PXEServiceKitTests.DownloadDestinationTests", "staleDestinationPreserved()"),
        ("PXEServiceKitTests.DownloadDestinationTests", "linkedDestinationPreserved()"),
        ("PXEServiceKitTests.DownloadDestinationTests", "invalidBeforeCreation()"),
        ("PXEServiceKitTests.DownloadValidatorTests", "strongEntityTags()"),
        ("PXEServiceKitTests.DownloadValidatorTests", "resumeRequestValidation()"),
        ("PXEServiceKitTests.DownloadValidatorTests", "exactResumeETag()"),
        ("PXEServiceKitTests.DownloadValidatorTests", "exactContentRange()"),
        ("PXEServiceKitTests.DownloadRedirectMetadataTests", "catalogRedirectURL()"),
        ("PXEServiceKitTests.DownloadRedirectMetadataTests", "optionalLastModified()"),
        ("PXEServiceKitTests.HelperMaintenanceWindowTests", "elapsedDeadline()"),
        ("PXEServiceKitTests.HelperMaintenanceWindowTests", "rollback()"),
        ("PXEServiceKitTests.HelperMaintenanceWindowTests", "staleRollback()"),
        ("PXEServiceKitTests.LocalHelperPackagingTests", "localLaneIsExplicit()"),
        ("PXEServiceKitTests", "leaseHeartbeat()"),
        ("PXEServiceKitTests", "expiredLeaseTransitions()"),
        ("PXEServiceKitTests", "runnerElapsedLease()"),
        ("PXEServiceKitTests", "runnerBridgeExpiry()"),
        ("PXEServiceKitTests", "runnerLeaseIdentity()"),
        ("PXEServiceKitTests", "monotonicLeaseEnforcement()"),
        ("PXEServiceKitTests", "leaseReclaim()"),
        ("PXEServiceKitTests", "actorLeaseReleaseAndClear()"),
        ("PXEServiceKitTests.ServiceSessionInventoryTests", "freshStop()"),
        ("PXEServiceKitTests.ServiceSessionInventoryTests", "retainedHistory()"),
        ("PXEServiceKitTests.ServiceSessionInventoryTests", "hiddenSession()"),
        ("PXEServiceKitTests.ServiceSessionInventoryTests", "interruptedHistory()"),
        ("PXEServiceKitTests.ServiceSessionInventoryTests", "incompleteStop()"),
        ("PXEServiceKitTests.ServiceSessionInventoryTests", "recoveryGuidance()"),
        ("PXEServiceKitTests.ServiceEventJournalTests", "monotonicReplayAndRetentionGap()"),
        ("PXEServiceKitTests.TransferRateEvidenceTests", "rateWindow()"),
        ("PXEServiceKitTests.RuntimeOutputTests", "lossIsAppliedInStreamOrder(eviction:)"),
        ("PXEServiceKitTests.RuntimeOutputTests", "reservedWirePrefix(suffix:)"),
    },
    "studio": {
        ("PXEStudioAppTests.StudioBrandTests", "downloadNotes()"),
        ("PXEStudioAppTests.StudioUpdatePolicyTests", "legacyChannelMatchesDisplay()"),
        ("PXEStudioAppTests.StudioUpdatePolicyTests", "callbackLifetime()"),
        ("PXEStudioAppTests.StudioEvidenceTimeTests", "evidenceWindow()"),
        ("PXEStudioAppTests.StudioEvidenceTimeTests", "rollbackRecovery()"),
        ("PXEStudioAppTests.StudioSupportSummaryTests", "metadata()"),
        ("PXEStudioAppTests.StudioSupportSummaryTests", "staleChecks()"),
        ("PXEStudioAppTests.StudioSupportSummaryTests", "retainedDiagnosticReport()"),
        ("PXEStudioAppTests.StudioSupportSummaryTests", "completedDiagnosticReport()"),
        ("PXEStudioAppTests.StudioOperationHistoryPresentationTests", "waitsForDownloadHistory()"),
        ("PXEStudioAppTests.StudioDownloadConfirmationTests", "changedJob()"),
        ("PXEStudioAppTests.StudioDownloadConfirmationTests", "activeTransfer()"),
        ("PXEStudioAppTests.StudioDownloadConfirmationTests", "verificationEvidence()"),
        ("PXEStudioAppTests.StudioDownloadConfirmationTests", "progressAnnouncement()"),
        ("PXEStudioAppTests.StudioDownloadFreshnessTests", "regressedRevision()"),
        ("PXEStudioAppTests.StudioEventReplayTests", "lateReply()"),
        ("PXEStudioAppTests.StudioEventReplayTests", "lateFailure()"),
        ("PXEStudioAppTests.StudioEventReplayTests", "movingTail()"),
        ("PXEStudioAppTests.StudioEventReplayTests", "progressWhileWaiting()"),
        ("PXEStudioAppTests.StudioActivityUpdatesTests", "pauseSnapshot()"),
        ("PXEStudioAppTests.StudioActivityUpdatesTests", "followTarget()"),
        ("PXEStudioAppTests.StudioActivityUpdatesTests", "updateStatus()"),
    },
}


def stage(directory):
    shutil.copyfile(PACKAGE / "Package.swift", directory / "Package.swift")
    if sys.platform.startswith("linux"):
        shutil.copyfile(PACKAGE / "Package.resolved", directory / "Package.resolved")
        shutil.copytree(PACKAGE / "Sources", directory / "Sources")
    for relative in ("Sources/PXECore", "Tests/PXECoreTests"):
        shutil.copytree(ROOT / relative, directory / relative)
    # Keep the reduced service and app targets separate from the full source
    # trees linked below. Only complete, unmodified Swift files are compiled.
    for target, files in (
        ("PXEServiceKit", (
            "BundledRuntimeManifest", "CatalogMetadataStore", "CatalogStore",
            "DownloadCatalogStore", "DownloadTransferContract", "DownloadTransport", "GemmaVerdictEnrichment",
            "LocalRecipeArchiveReader", "LocalRecipeTrustValidation", "ServiceError",
            "HelperMaintenanceWindow", "ServiceEventJournal", "ServiceLeaseManager", "ServiceModels",
            "ServiceSessionInventory", "ServiceTelemetryModels",
        )),
        ("PXEStudioApp", (
            "StudioBuildInfo", "StudioUpdateConfiguration", "StudioServiceStatus", "StudioEventReplay",
            "StudioFeatureState", "StudioOperationState",
            "StudioGuidedSetupProgress", "StudioOperationHistoryPresentation",
        )),
    ):
        reduced = directory / "PortableSources" / target
        reduced.mkdir(parents=True)
        for name in files:
            shutil.copyfile(ROOT / "Sources" / target / f"{name}.swift", reduced / f"{name}.swift")
    for target, files in (
        ("PXEServiceKitTests", (
            "BundledRuntimeManifestTests", "CatalogMigrationTests", "DataRootMigrationContractTests",
            "DownloadTransferContractTests", "HelperMaintenanceWindowTests",
            "ServiceEventJournalTests", "ServiceLeaseManagerTests", "ServiceSessionInventoryTests",
            "RuntimeObservationParserTests", "LocalHelperPackagingTests",
        )),
        ("PXEStudioAppTests", (
            "StudioBrandTests", "StudioBuildInfoTests", "StudioUpdatePolicyTests", "StudioSupportSummaryTests",
            "SparkleUpdateConfigurationE2ETests", "StudioEventReplayTests",
            "StudioLoadableStateTests", "StudioSettingsFlowPresentationTests",
        )),
    ):
        tests = Path("Tests") / target
        (directory / tests).mkdir()
        for name in files:
            test = tests / f"{name}.swift"
            shutil.copyfile(ROOT / test, directory / test)
    for name, source in (("RuntimeManifestVerifier", "validate-runtime-manifest.swift"),
                         ("UpdateArchiveVerifier", "verify-update-archive.swift")):
        verifier = directory / "Sources" / name
        verifier.mkdir()
        shutil.copyfile(ROOT / "Scripts" / source, verifier / "main.swift")
    integration = Path("Tests/PXEStudioIntegrationTests")
    (directory / integration).mkdir()
    for suite in ("ReleaseToolingTests", "DistributionScriptContractTests"):
        test = integration / f"{suite}.swift"
        shutil.copyfile(ROOT / test, directory / test)
    # The integration tests read source files relative to #filePath. Link their
    # fixtures without duplicating boot assets, model weights or Cargo output.
    for relative in ("Scripts", "Resources", "Sources/PXEStudioApp", "Sources/PXEServiceKit",
                     "Packaging/Homebrew/Casks", "Tools/WinPEBootstrap/src", "project.yml", "THIRD_PARTY_NOTICES.md"):
        target = directory / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.symlink_to(ROOT / relative)


def check_suite(swift, directory, label, selection):
    # SwiftPM can return zero for an empty filter. Accept its split XCTest and
    # Swift Testing reports only from this invocation, even on a retry.
    reports = Path(tempfile.mkdtemp(prefix=f"{label}-reports-", dir=directory))
    report = reports / f"{label}.xml"
    subprocess.run([*swift, "--no-parallel", "--filter", selection,
                    "--xunit-output", report], cwd=directory, check=True)
    cases = set()
    for path in reports.glob(f"{label}*.xml"):
        if path.is_symlink() or not path.is_file():
            sys.exit(f"Expected a regular {label} report: {path.name}")
        try:
            result = ET.parse(path)
        except (OSError, ET.ParseError) as error:
            sys.exit(f"Cannot read {label} report {path.name}: {error}")
        for node in result.iter():
            if node.tag in ("failure", "error") or (
                node.tag in ("testsuites", "testsuite")
                and any(node.get(field, "0") != "0" for field in ("errors", "failures"))
            ):
                sys.exit(f"Reported failure or error in {label} tests: {path.name}")
            if node.tag == "testcase" and node.find("skipped") is None:
                cases.add((node.get("classname"), node.get("name")))
    if not cases:
        sys.exit(f"No {label} tests executed.")
    missing = REQUIRED_CASES.get(label, set()) - cases
    if missing:
        names = ", ".join(f"{suite}.{method}" for suite, method in sorted(missing))
        sys.exit(f"Required {label} tests did not run: {names}")
    return cases


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--source-only", action="store_true",
                        help="test both verifiers on inert fixtures without reading boot binaries")
    args = parser.parse_args()
    if not shutil.which("swift") or not Path("/bin/zsh").is_file():
        sys.exit("The portable checks need Swift 6.4 and /bin/zsh.")
    if sys.platform.startswith("linux"):
        packages = ("sqlite3", "zlib")
        if not shutil.which("pkg-config") or subprocess.run(["pkg-config", "--exists", *packages]).returncode:
            sys.exit(f"Install pkg-config and the development headers for {', '.join(packages)}.")
    fixture_args = []
    if args.source_only:
        print("Source checks only. Runtime tests use inert fixtures. Boot payloads remain unverified.", flush=True)
        fixture_args = ["--source-only"]
    else:
        # Missing or damaged release inputs must still stop the ordinary gate.
        subprocess.run([sys.executable, "-B", ROOT / "Scripts/verify-runtime-inputs.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-runtime-inputs.py", *fixture_args], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-portable-gate.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-winpe-candidate.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-operator-entrypoints.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-uninstall-preflight.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-installer-upgrade.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-package-publication-exit-cleanup.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-product-migration-trap-scope.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-local-model-verifier.py"], check=True)
    subprocess.run(["/bin/zsh", "-f", ROOT / "Scripts/verify-third-party-licenses.sh",
                    ROOT / "Resources/App/ThirdParty"], check=True)
    with tempfile.TemporaryDirectory(prefix="PXE-portable-") as temporary:
        directory = Path(temporary)
        stage(directory)
        options = ["--jobs", str(min(os.cpu_count() or 2, 4))]
        if sys.platform.startswith("linux"):
            options.append("--force-resolved-versions")
        build = ["swift", "build", *options]
        for product in ("RuntimeManifestVerifier", "UpdateArchiveVerifier"):
            subprocess.run([*build, "--product", product], cwd=directory, check=True)
        bin_path = subprocess.check_output([*build, "--show-bin-path"], cwd=directory, text=True).strip()
        checker = Path(bin_path) / "RuntimeManifestVerifier"
        if not args.source_only:
            subprocess.run([checker, "--check", "--root", ROOT / "Resources/App/ThirdParty"], check=True)
        subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-runtime-manifest.py"],
                       env={**os.environ, "RUNTIME_MANIFEST_CHECKER": str(checker)}, check=True)
        subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-update-publication.py"],
                       env={**os.environ, "UPDATE_ARCHIVE_CHECKER": str(Path(bin_path) / "UpdateArchiveVerifier")},
                       check=True)
        swift = ["swift", "test", *options]
        check_suite(swift, directory, "core", r"^PXECoreTests\.")
        check_suite([*swift, "--skip-build"], directory, "service", r"^PXEServiceKitTests\.")
        check_suite([*swift, "--skip-build"], directory, "studio", r"^PXEStudioAppTests\.")
        for suite, names in (("ReleaseToolingTests", RELEASE_TESTS),
                             ("DistributionScriptContractTests", DISTRIBUTION_TESTS)):
            selection = rf"^PXEStudioIntegrationTests\.{suite}/(" + "|".join(names) + r")\("
            actual = check_suite([*swift, "--skip-build"], directory, suite, selection)
            expected = {(f"PXEStudioIntegrationTests.{suite}", name + "()") for name in names}
            if expected != actual:
                sys.exit(f"Unexpected {suite} selection: {sorted(expected ^ actual)}")

    if args.source_only:
        print("Source checks passed. Real boot payloads, native builds and installation remain unverified.")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode or 1)
