#!/usr/bin/env python3
"""Test domain code and inert release fixtures without building or starting the app."""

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
        ("PXEServiceKit", ("ServiceError", "ServiceEventJournal", "ServiceTelemetryModels")),
        ("PXEStudioApp", (
            "StudioBuildInfo", "StudioUpdateConfiguration",
            "StudioFeatureState", "StudioOperationState",
            "StudioGuidedSetupProgress", "StudioOperationHistoryPresentation",
        )),
    ):
        reduced = directory / "PortableSources" / target
        reduced.mkdir(parents=True)
        for name in files:
            shutil.copyfile(ROOT / "Sources" / target / f"{name}.swift", reduced / f"{name}.swift")
    for target, files in (
        ("PXEServiceKitTests", ("ServiceEventJournalTests", "RuntimeObservationParserTests")),
        ("PXEStudioAppTests", (
            "StudioBuildInfoTests", "StudioUpdatePolicyTests",
            "SparkleUpdateConfigurationE2ETests",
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
    # SwiftPM can exit successfully when a filter matches nothing. Check actual
    # Swift Testing results, separately per product so reports cannot overwrite
    # one another.
    report = directory / f"{label}.xml"
    subprocess.run([*swift, "--no-parallel", "--filter", selection,
                    "--xunit-output", report], cwd=directory, check=True)
    cases = {(case.get("classname"), case.get("name"))
             for path in directory.glob(f"{label}*.xml")
             for case in ET.parse(path).iter("testcase") if case.find("skipped") is None}
    if not cases:
        sys.exit(f"No {label} tests executed.")
    return cases


def main():
    if not shutil.which("swift") or not Path("/bin/zsh").is_file():
        sys.exit("The portable checks need Swift 6.4 and /bin/zsh.")
    if sys.platform.startswith("linux"):
        packages = ("sqlite3", "zlib")
        if not shutil.which("pkg-config") or subprocess.run(["pkg-config", "--exists", *packages]).returncode:
            sys.exit(f"Install pkg-config and the development headers for {', '.join(packages)}.")
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/verify-runtime-inputs.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-runtime-inputs.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-operator-entrypoints.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-uninstall-preflight.py"], check=True)
    subprocess.run([sys.executable, "-B", ROOT / "Scripts/test-installer-upgrade.py"], check=True)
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


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode or 1)
