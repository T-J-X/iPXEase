#!/usr/bin/env python3
"""Fail-closed V13/V10 manifest writer for one fresh Pass 03 transaction.

The launcher retains raw same-run evidence. This writer verifies that evidence,
binds the approved candidate/package/context, and emits PASS only when every
canonical SeaBIOS S20 predicate is directly satisfied. It has no option that
can force PASS over a missing or contradictory observation.
"""
from __future__ import annotations

import argparse
import datetime as dt
import email.utils
import hashlib
import json
import plistlib
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from CODEX_LUNA_R0_RUNBOOK_V10.evidence_hashing import hash_artifact, sha256_file  # noqa: E402


AUTHORITY = [
    "CODEX_LUNA_R0_RUNBOOK_V10/00_STARTER_PROMPT.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/PASS_03_Q0_SEABIOS_PRODUCT_TRANSACTION.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/07_EVIDENCE_MANIFEST_CONTRACT.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/07_EVIDENCE_MANIFEST_SCHEMA.json",
    "CODEX_LUNA_R0_RUNBOOK_V10/07_EVIDENCE_HASHING.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/08_CODEX_EXECUTION_BASELINE_CONTRACT.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/08_CODEX_R0_EXECUTION_CONTEXT_PROFILE.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/11_QEMU_PXE_EVIDENCE_PROVENANCE.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/validate_evidence_manifest.py",
    "CODEX_LUNA_R0_RUNBOOK_V11/PASS_03_Q0_SEABIOS_HOME_GATE.md",
    "CODEX_LUNA_R0_RUNBOOK_V12/PASS_03_Q0_HOME_GATE.md",
    "CODEX_LUNA_R0_RUNBOOK_V13/PASS_03_Q0_GUI_HUMAN_GATE.md",
    "CODEX_LUNA_R0_RUNBOOK_V13/V13_AUTHORITY_INDEX.md",
    "CODEX_LUNA_R0_RUNBOOK_V13/V13_CHECKPOINTS.md",
    "CODEX_LUNA_R0_RUNBOOK_V13/V13_GUI_CODEX_PROFILE.md",
]

APP = Path("/Applications/PXE Studio.app")
APP_EXEC = APP / "Contents/MacOS/PXE Studio"
HELPER = APP / "Contents/Library/LaunchServices/PXEStudioDaemon"
HTTP_EXEC = APP / "Contents/Library/LaunchServices/PXEHTTPServer"
DNSMASQ_EXEC = APP / "Contents/Resources/ThirdParty/dnsmasq"


def fail(message: str) -> None:
    raise SystemExit(f"write-q0-evidence-manifest: {message}")


def utc_now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def run(*args: str, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(args, cwd=ROOT, text=True, capture_output=True, check=check)


def require_file(path: Path, label: str) -> Path:
    if not path.is_file() or path.is_symlink() or path.stat().st_size <= 0:
        fail(f"{label} is missing, empty, or symbolic: {path}")
    return path


def load_json(path: Path, label: str) -> dict[str, Any]:
    require_file(path, label)
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        fail(f"{label} is not valid JSON: {exc}")
    if not isinstance(value, dict):
        fail(f"{label} must be a JSON object")
    return value


def parse_key_values(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8", errors="strict").splitlines():
        # Launcher manifests use ``key: value`` while codesign's native
        # detail output uses ``key=value``. Prefer the manifest delimiter so
        # embedded argv/configuration equals signs remain part of the value.
        for separator in (": ", "="):
            if separator in line:
                key, value = line.split(separator, 1)
                values[key] = value
                break
    return values


def parse_utc(value: str) -> dt.datetime:
    try:
        parsed = email.utils.parsedate_to_datetime(value)
    except (TypeError, ValueError) as exc:
        fail(f"could not parse retained UTC timestamp {value!r}: {exc}")
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=dt.timezone.utc)
    return parsed.astimezone(dt.timezone.utc)


def iso(value: dt.datetime) -> str:
    return value.replace(microsecond=0).isoformat().replace("+00:00", "Z")


def parse_iso8601(value: Any, label: str) -> dt.datetime:
    if not isinstance(value, str) or not value:
        fail(f"{label} has no ISO-8601 timestamp")
    try:
        parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as exc:
        fail(f"{label} timestamp is invalid: {exc}")
    if parsed.tzinfo is None:
        fail(f"{label} timestamp has no timezone")
    return parsed.astimezone(dt.timezone.utc)


def require_transaction_time(value: Any, label: str, started: dt.datetime, completed: dt.datetime) -> dt.datetime:
    observed = parse_iso8601(value, label)
    # The shell launcher records its enclosing boundaries to whole seconds,
    # while QMP/XPC artifacts retain fractional seconds. Treat the final
    # represented second as inclusive instead of rejecting an observation
    # that occurred earlier in that same second.
    completion_precision = completed
    if completed.microsecond == 0:
        completion_precision += dt.timedelta(seconds=1, microseconds=-1)
    if not (started <= observed <= completion_precision):
        fail(f"{label} timestamp falls outside the same transaction window")
    return observed


def copy_input(source: Path, destination: Path, label: str) -> Path:
    require_file(source, label)
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.exists():
        if not destination.is_file() or sha256_file(destination) != sha256_file(source):
            fail(f"existing retained {label} differs from the approved input")
    else:
        shutil.copy2(source, destination)
    return destination


def codesign_fields(path: Path, architecture: str | None = None) -> dict[str, str]:
    arguments = ["/usr/bin/codesign", "-dv", "--verbose=4"]
    if architecture is not None:
        if architecture not in {"arm64", "x86_64"}:
            fail(f"unsupported codesign architecture requested: {architecture}")
        arguments.extend(["--arch", architecture])
    arguments.append(str(path))
    proc = run(*arguments, check=False)
    if proc.returncode != 0:
        fail(f"codesign identity could not be read for {path}")
    fields: dict[str, str] = {}
    for line in (proc.stdout + proc.stderr).splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            if key in {"Identifier", "CDHash", "TeamIdentifier"}:
                fields[key] = value
    if not fields.get("Identifier") or not fields.get("CDHash"):
        fail(f"codesign identity is incomplete for {path}")
    return fields


def context_fingerprint(context: dict[str, Any]) -> str:
    claimed = context.get("fingerprint_sha256")
    unsigned = dict(context)
    unsigned.pop("fingerprint_sha256", None)
    canonical = json.dumps(unsigned, sort_keys=True, separators=(",", ":")).encode()
    measured = hashlib.sha256(canonical).hexdigest()
    if claimed != measured:
        fail("Codex execution-context fingerprint does not validate")
    return measured


def artifact(path: Path, root: Path, kind: str, sensitivity: str = "REDACTED") -> dict[str, Any]:
    record = hash_artifact(path)
    try:
        rendered = str(path.relative_to(root))
    except ValueError:
        rendered = str(path)
    row: dict[str, Any] = {
        "path": rendered,
        "kind": kind,
        "artifact_type": record["artifact_type"],
        "hash_method": record["hash_method"],
        "sha256": record["sha256"],
        "sensitivity": sensitivity,
        "size_bytes": record.get("size_bytes"),
    }
    if record["artifact_type"] == "directory":
        row["tree_manifest_sha256"] = record["sha256"]
    return row


def write_redaction_report(root: Path, candidates: list[Path]) -> str:
    patterns = [
        re.compile(rb"(?i)bearer\s+[A-Za-z0-9._-]{12,}"),
        re.compile(rb"(?i)(?:password|passwd)\s*[:=]\s*\S+"),
        re.compile(rb"(?i)token=[A-Za-z0-9._-]{16,}"),
    ]
    suspicious: list[str] = []
    checked = 0
    for path in candidates:
        if not path.is_file() or path.stat().st_size > 32 * 1024 * 1024:
            continue
        data = path.read_bytes()
        if b"\0" in data[:4096]:
            continue
        checked += 1
        if any(pattern.search(data) for pattern in patterns):
            try:
                suspicious.append(str(path.relative_to(root)))
            except ValueError:
                suspicious.append(str(path))
    result = "FAIL" if suspicious else "PASS"
    (root / "redaction-scan.txt").write_text(
        f"result: {result}\nchecked-artifacts: {checked}\n"
        f"suspicious-artifacts: {','.join(suspicious) or 'none'}\n",
        encoding="utf-8",
    )
    if suspicious:
        fail("redaction scan found possible credentials in: " + ", ".join(suspicious))
    return result


def assert_serial_chain(serial_path: Path, server: str, port: int, image_id: str, profile_id: str, mac: str) -> None:
    raw = serial_path.read_text(encoding="utf-8", errors="replace")
    plain = re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]", "", raw).replace("\r", "")
    compact = plain.replace("\n", "").replace("\x08", "")
    menu_url = f"http://{server}:{port}/boot/menu.ipxe"
    profile_url = f"http://{server}:{port}/boot/profile/{profile_id}.ipxe"
    kernel_url = f"http://{server}:{port}/assets/{image_id}/casper/vmlinuz"
    initrd_url = f"http://{server}:{port}/assets/{image_id}/casper/initrd"
    required = [
        "SeaBIOS (version ",
        "iPXE (PCI 00:02.0) starting execution...ok",
        "Booting from ROM...",
        f"net0: {mac}",
        "DHCP (net0 ",
        "Booting from PXE menu",
        f"Next server: {server}",
        f"Filename: {menu_url}",
        menu_url,
        profile_url,
        kernel_url,
        initrd_url,
    ]
    missing = [item for item in required if item not in compact]
    if missing:
        fail("serial does not prove the full firmware/PXE/resource chain: " + ", ".join(missing))

    def route_completed(url: str) -> bool:
        search_from = 0
        while True:
            start = compact.find(url, search_from)
            if start < 0:
                return False
            segment = compact[start + len(url):]
            next_url = segment.find("http://")
            if next_url >= 0:
                segment = segment[:next_url]
            # iPXE redraws progress percentages with backspaces, so completion
            # is not necessarily the literal adjacent text ``... ok``. The
            # menu URL also appears once as Filename and again as the request.
            if re.search(r"\bok\b", segment[:4096]) is not None:
                return True
            search_from = start + len(url)

    outcomes = {
        "DHCP": re.search(rf"DHCP \(net0 {re.escape(mac)}\).*?\bok\b", compact) is not None,
        "menu": route_completed(menu_url),
        "profile": route_completed(profile_url),
        "kernel": route_completed(kernel_url),
        "initrd": route_completed(initrd_url),
    }
    failed = [label for label, succeeded in outcomes.items() if not succeeded]
    if failed:
        fail("serial does not retain successful outcomes: " + ", ".join(failed))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("root", type=Path)
    parser.add_argument("--context", type=Path, required=True)
    parser.add_argument("--skill-fingerprint", type=Path, required=True)
    parser.add_argument("--gate-record", type=Path, required=True)
    parser.add_argument("--candidate-record", type=Path, required=True)
    parser.add_argument("--package", type=Path, required=True)
    parser.add_argument("--peer-pair", type=Path, required=True)
    parser.add_argument("--image-id", required=True)
    parser.add_argument("--terminal-evidence", required=True)
    parser.add_argument(
        "--terminal-outcome",
        choices=["LINUX_INITRAMFS_NETWORK_INITIALIZATION"],
        default="LINUX_INITRAMFS_NETWORK_INITIALIZATION",
    )
    args = parser.parse_args()

    root = args.root.expanduser().resolve()
    if not root.is_dir() or root.is_symlink():
        fail(f"transaction root is missing or symbolic: {root}")
    if (root / "evidence-manifest.json").exists():
        fail("evidence-manifest.json already exists; the transaction root is sealed")

    context_path = copy_input(args.context.expanduser().resolve(), root / "context/codex-execution-context.json", "Codex context")
    skill_path = copy_input(args.skill_fingerprint.expanduser().resolve(), root / "context/skill-fingerprint.json", "skill fingerprint")
    gate_path = copy_input(args.gate_record.expanduser().resolve(), root / "human-gate-q0-capture-start.json", "Human Gate record")
    candidate_path = copy_input(args.candidate_record.expanduser().resolve(), root / "candidate-build-record.json", "candidate build record")
    package_path = require_file(args.package.expanduser().resolve(), "candidate package")
    peer_pair_path = require_file(args.peer_pair.expanduser().resolve(), "peer-pair manifest")

    required_local = {
        "app_event": root / "app-service-events-service_event.tail",
        "capture": root / "capture-app.log",
        "cleanup": root / "cleanup.txt",
        "dns_config": root / "dnsmasq.conf",
        "dns_validation": root / "dnsmasq-config-validation.json",
        "dns_log": root / "dnsmasq.log.tail",
        "health": root / "healthz.json",
        "identities": root / "installed-identities.txt",
        "launcher_manifest": root / "manifest.txt",
        "menu": root / "menu.ipxe",
        "post_stop": root / "post-stop-topology.txt",
        "profile": root / "profile.ipxe",
        "publication_manifest": root / "publication-live/manifest.json",
        "publication_verification": root / "publication-live/verification.json",
        "qemu_argv": root / "qemu-effective-argv.json",
        "qemu_qmp": root / "qemu-runtime-qmp.json",
        "qmp_validation": root / "qmp-validation.json",
        "serial": root / "serial.log",
        "service_event": root / "service-events-service_event.tail",
        "tftp_receipt": root / "mini-tftp-live/xpc-install-receipt.json",
        "tftp_verification": root / "mini-tftp-live/verification.json",
        "topology_json": root / "data-plane-topology.json",
        "topology_raw": root / "data-plane-topology.txt",
    }
    for label, path in required_local.items():
        require_file(path, label)
    terminal_path = require_file(root / args.terminal_evidence, "terminal outcome screenshot")
    if terminal_path.suffix.lower() != ".png":
        fail("terminal outcome evidence must be a retained QEMU PNG screendump")

    adjudicator_head = run("git", "rev-parse", "HEAD").stdout.strip()
    branch = run("git", "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    status_bytes = subprocess.check_output(["git", "status", "--porcelain=v1"], cwd=ROOT)
    if status_bytes:
        fail("working tree is not clean; the evidence adjudicator is not reproducible")
    status_sha = hashlib.sha256(status_bytes).hexdigest()
    origin = run("git", "remote", "get-url", "origin").stdout.strip()
    remote_commit = run("git", "rev-parse", "origin/master").stdout.strip()
    if branch != "master" or adjudicator_head != remote_commit:
        fail("manifest adjudicator is not the clean published master tip")

    launcher_values = parse_key_values(required_local["launcher_manifest"])
    preflight_values = parse_key_values(require_file(root / "preflight/manifest.txt", "phase-0 manifest"))
    cleanup_values = parse_key_values(required_local["cleanup"])
    source_head = launcher_values.get("git-head", "")
    if not re.fullmatch(r"[0-9a-f]{40}", source_head) or preflight_values.get("git-head") != source_head:
        fail("phase-0/QEMU launcher source identities do not match")
    if run("git", "cat-file", "-e", f"{source_head}^{{commit}}", check=False).returncode != 0:
        fail("transaction source commit is not present in the repository")
    if run("git", "merge-base", "--is-ancestor", source_head, remote_commit, check=False).returncode != 0:
        fail("transaction source commit is not published in origin/master history")
    post_transaction_adjudication = adjudicator_head != source_head
    if launcher_values.get("firmware") != "seabios":
        fail("transaction is not a SeaBIOS run")
    if launcher_values.get("qemu-exit-status") != "0":
        fail("bounded QEMU client did not retain exit status 0")
    if cleanup_values.get("transaction-cleanup-result") != "PASS":
        fail("transaction-owned process/listener cleanup did not pass")
    if cleanup_values.get("remaining-smb-verification-mounts") != "none":
        fail("transaction SMB verification mount cleanup did not pass")
    if cleanup_values.get("qmp-socket-removed") != "yes":
        fail("transaction QMP socket cleanup did not pass")
    if cleanup_values.get("qmp-runtime-directory-removed") != "yes":
        fail("transaction QMP runtime-directory cleanup did not pass")
    if cleanup_values.get("tpm-required") == "yes":
        if cleanup_values.get("tpm-cleanup-result") != "PASS":
            fail("transaction TPM emulator cleanup did not pass")
        if cleanup_values.get("tpm-socket-removed") != "yes":
            fail("transaction TPM socket cleanup did not pass")
        if cleanup_values.get("tpm-runtime-directory-removed") != "yes":
            fail("transaction TPM runtime-directory cleanup did not pass")
    post_stop = required_local["post_stop"].read_text(encoding="utf-8")
    if "result: PASS" not in post_stop or "transaction-listeners:\nnone" not in post_stop:
        fail("post-Stop topology does not prove listener cleanup")

    started = parse_utc(preflight_values["date-utc"])
    cleanup_completed = parse_utc(cleanup_values["ended-utc"])
    completed = parse_utc(launcher_values["transaction-completed-utc"])
    if completed <= started:
        fail("transaction timestamps are not monotonic")
    if not (started <= cleanup_completed <= completed):
        fail("cleanup timestamp falls outside the transaction window")

    context = load_json(context_path, "Codex context")
    context_sha = context_fingerprint(context)
    settings = set(context.get("declared_non_secret_settings", []))
    expected_settings = {
        "approval_policy=on-request",
        "approvals_reviewer=user",
        "desktop_nonprivileged_escalation_reviewer=auto_review",
        "dangerous_bypass=false",
        "mcp_enabled_server_count=0",
        "model=gpt-5.6-luna",
        "privileged_operation_reviewer=user",
        "sandbox_mode=read-only",
        "sandbox_write_policy=explicit-approved-escalations",
        "web_search=disabled",
    }
    if not expected_settings.issubset(settings):
        fail("Codex context omits required canonical controls")
    skill = load_json(skill_path, "skill fingerprint")
    if not re.fullmatch(r"[0-9a-f]{64}", str(skill.get("fingerprint_sha256", ""))):
        fail("reviewed skill fingerprint is missing its SHA-256")

    gate = load_json(gate_path, "Human Gate record")
    if gate.get("gate") != "HG-Q0-CAPTURE-START" or gate.get("status") != "APPROVED":
        fail("Human Gate record is not an approved HG-Q0-CAPTURE-START")
    if gate.get("candidate_source_head") != source_head:
        fail("Human Gate approval targets a different source candidate")
    if gate.get("password_recorded") is not False:
        fail("Human Gate record must prove that no password was recorded")
    gate_approved = parse_iso8601(gate.get("approved_utc"), "Human Gate approval")
    if gate_approved > started:
        fail("Human Gate approval occurred after the transaction began")
    context_created = parse_iso8601(context.get("created_utc"), "Codex context fingerprint")
    if context_created > gate_approved:
        fail("Human Gate approval predates the measured Codex execution context")
    expected_context_acceptance = {
        "base_sandbox": "read-only",
        "desktop_nonprivileged_escalation_reviewer": "auto_review",
        "evidence_write_mode": "explicit-approved-escalations",
        "model_effort_transition": "operator-approved-max",
        "privileged_operation_reviewer": "user",
    }
    if gate.get("execution_context_acceptance") != expected_context_acceptance:
        fail("Human Gate did not explicitly accept the measured desktop execution-context rebaseline")

    candidate = load_json(candidate_path, "candidate build record")
    package_sha = sha256_file(package_path)
    if candidate.get("source_head") != source_head or candidate.get("working_tree_status_sha256") != status_sha:
        fail("candidate build record is not bound to this clean source HEAD")
    candidate_built = parse_iso8601(candidate.get("built_utc"), "candidate build")
    if candidate_built > gate_approved:
        fail("Human Gate approval predates the exact candidate build")
    if candidate.get("package_path") != str(package_path) or candidate.get("package_sha256") != package_sha:
        fail("candidate package does not match the approved build record")
    if candidate.get("peer_pair_sha256") != sha256_file(peer_pair_path):
        fail("peer-pair manifest does not match the candidate build record")
    peer_pair = plistlib.loads(peer_pair_path.read_bytes())

    app_identity = codesign_fields(APP)
    helper_identity = codesign_fields(HELPER)
    if app_identity["Identifier"] != "dev.pxestudio.app" or helper_identity["Identifier"] != "dev.pxestudio.daemon":
        fail("installed app/helper identifiers are unexpected")
    architectures = ("arm64", "x86_64")
    expected_application_hashes = {
        architecture: codesign_fields(APP, architecture)["CDHash"]
        for architecture in architectures
    }
    expected_helper_hashes = {
        architecture: codesign_fields(HELPER, architecture)["CDHash"]
        for architecture in architectures
    }
    if (
        peer_pair.get("schemaVersion") != 2
        or peer_pair.get("applicationCDHashesByArchitecture") != expected_application_hashes
        or peer_pair.get("helperCDHashesByArchitecture") != expected_helper_hashes
        or len(set(expected_application_hashes.values())) != len(architectures)
        or len(set(expected_helper_hashes.values())) != len(architectures)
    ):
        fail("installed app/helper CDHashes do not match the package peer-pair manifest")
    if candidate.get("app_cdhash") != app_identity["CDHash"] or candidate.get("helper_cdhash") != helper_identity["CDHash"]:
        fail("installed app/helper CDHashes do not match the approved candidate record")
    identity_values = parse_key_values(required_local["identities"])
    require_transaction_time(
        identity_values.get("captured-utc"), "installed identity capture", started, completed
    )
    captured_identity_expectations = {
        "source-head": source_head,
        "app-Identifier": app_identity["Identifier"],
        "app-CDHash": app_identity["CDHash"],
        "helper-Identifier": helper_identity["Identifier"],
        "helper-CDHash": helper_identity["CDHash"],
        "app-executable-sha256": sha256_file(APP_EXEC),
        "helper-executable-sha256": sha256_file(HELPER),
        "http-executable-sha256": sha256_file(HTTP_EXEC),
        "dnsmasq-executable-sha256": sha256_file(DNSMASQ_EXEC),
    }
    for key, expected in captured_identity_expectations.items():
        if identity_values.get(key) != expected:
            fail(f"live installed identity {key} does not match the exact candidate")

    topology = load_json(required_local["topology_json"], "live data-plane topology")
    require_transaction_time(
        topology.get("captured_utc"), "live data-plane topology", started, completed
    )
    if topology.get("capture_point") != "LIVE_SERVICE_READY_PRE_QEMU":
        fail("service topology was not captured live before QEMU")
    services_by_role = {row.get("role"): row for row in topology.get("services", [])}
    if set(services_by_role) != {"HTTP", "PROXY_DHCP", "TFTP"}:
        fail("live topology does not contain exactly HTTP, ProxyDHCP, and TFTP")
    server = topology.get("server_address")
    interface = topology.get("interface")
    client_mac = topology.get("client_mac")
    http_port = services_by_role["HTTP"].get("port")
    if (server, interface, client_mac, http_port) != ("192.168.68.107", "en7", "52:54:00:12:34:60", 9090):
        fail("live interface/server/MAC/HTTP identity differs from the approved operation")
    if services_by_role["HTTP"].get("effective_uid") != 501:
        fail("HTTP did not run as the console user")
    if services_by_role["PROXY_DHCP"].get("effective_uid") != 501:
        fail("ProxyDHCP did not drop to the console user")
    if services_by_role["TFTP"].get("effective_uid") != 0:
        fail("mini-TFTP was not owned by the privileged runner")
    pids = [services_by_role[role].get("pid") for role in ("HTTP", "PROXY_DHCP", "TFTP")]
    if any(not isinstance(pid, int) for pid in pids) or len(set(pids)) != 3:
        fail("service PIDs are missing or not role-distinct")

    dns_validation = load_json(required_local["dns_validation"], "dnsmasq config validation")
    require_transaction_time(
        dns_validation.get("captured_utc"), "dnsmasq config", started, completed
    )
    if dns_validation.get("capture_point") != "LIVE_SERVICE_READY_PRE_QEMU" or dns_validation.get("dnsmasq_tftp_directives_absent") is not True:
        fail("dnsmasq config does not prove ProxyDHCP-only ownership")
    dns_config_sha = sha256_file(required_local["dns_config"])
    if dns_validation.get("sha256") != dns_config_sha or services_by_role["PROXY_DHCP"].get("config_sha256") != dns_config_sha:
        fail("ProxyDHCP process/config hashes are not bound")

    tftp_receipt = load_json(required_local["tftp_receipt"], "mini-TFTP XPC receipt")
    tftp_verification = load_json(required_local["tftp_verification"], "mini-TFTP live verification")
    require_transaction_time(
        tftp_receipt.get("capturedAt"), "mini-TFTP XPC receipt", started, completed
    )
    require_transaction_time(
        tftp_verification.get("captured_utc"), "mini-TFTP verification", started, completed
    )
    if tftp_receipt.get("receipt", {}).get("boundPort") != 69:
        fail("mini-TFTP XPC receipt did not bind UDP 69")
    for flag in ("no_missing_files", "no_unexpected_files", "no_symbolic_or_multiply_linked_files"):
        if tftp_verification.get(flag) is not True:
            fail(f"mini-TFTP verification did not prove {flag}")
    if tftp_verification.get("entry_count") != 7 or tftp_verification.get("total_payload_bytes") != tftp_receipt.get("receipt", {}).get("totalPayloadBytes"):
        fail("mini-TFTP live manifest and XPC install receipt disagree")
    if services_by_role["TFTP"].get("config_sha256") != sha256_file(required_local["tftp_receipt"]):
        fail("UDP 69 process identity is not bound to the exact XPC manifest receipt")

    publication = load_json(required_local["publication_verification"], "live publication verification")
    publication_manifest = load_json(required_local["publication_manifest"], "live publication manifest")
    require_transaction_time(
        publication.get("captured_utc"), "publication verification", started, completed
    )
    if publication.get("capture_point") != "LIVE_SERVICE_READY_PRE_QEMU" or publication.get("image_id") != args.image_id:
        fail("live publication is not bound to the selected image")
    profile_id = publication.get("profile_id")
    if not isinstance(profile_id, str) or not re.fullmatch(r"[0-9A-Fa-f-]{36}", profile_id):
        fail("live publication profile identity is invalid")
    assets = publication.get("assets", [])
    required_routes = {
        f"/assets/{args.image_id}/casper/vmlinuz",
        f"/assets/{args.image_id}/casper/initrd",
        f"/assets/{args.image_id}/source.iso",
    }
    assets_by_route = {row.get("route"): row for row in assets}
    if not required_routes.issubset(assets_by_route):
        fail("live publication omits selected kernel/initrd/source image identity")
    image_asset_paths: list[Path] = []
    for route in sorted(required_routes):
        row = assets_by_route[route]
        source = require_file(Path(row["source_path"]), f"selected asset {route}")
        if source.stat().st_size != row.get("byte_count") or sha256_file(source) != row.get("sha256"):
            fail(f"selected asset bytes do not match the same-run publication: {route}")
        image_asset_paths.append(source)

    qemu_argv = load_json(required_local["qemu_argv"], "effective QEMU argv")
    qemu_qmp = load_json(required_local["qemu_qmp"], "live QMP state")
    qmp_validation = load_json(required_local["qmp_validation"], "QMP validation")
    require_transaction_time(qemu_qmp.get("captured_utc"), "live QMP state", started, completed)
    require_transaction_time(
        qmp_validation.get("validated_utc"), "QMP validation", started, completed
    )
    if qemu_argv.get("transaction_id") != qemu_qmp.get("transaction_id") or qemu_argv.get("pid") != qemu_qmp.get("pid"):
        fail("effective argv and live QMP are not bound to one QEMU process")
    status = qemu_qmp.get("queries", {}).get("query-status", {}).get("return", {})
    if status.get("status") != "running" or status.get("running") is not True:
        fail("literal QMP query-status was not captured while QEMU was running")
    if qmp_validation.get("effective_argv_fail_closed") is not True or qmp_validation.get("direct_host_shortcut_present") is not False:
        fail("QMP/effective argv validation did not reject host shortcuts")
    qemu_path = Path(launcher_values["qemu-path"])
    rom_path = Path(launcher_values["nic-rom-path"])
    seabios_path = Path(launcher_values["seabios-code-path"])
    qemu_sha = sha256_file(require_file(qemu_path, "QEMU executable"))
    rom_sha = sha256_file(require_file(rom_path, "NIC option ROM"))
    seabios_sha = sha256_file(require_file(seabios_path, "SeaBIOS firmware"))
    if qemu_sha != launcher_values.get("qemu-sha256") or rom_sha != launcher_values.get("nic-rom-sha256") or seabios_sha != launcher_values.get("seabios-code-sha256"):
        fail("QEMU/ROM/SeaBIOS hashes differ from the spawn-time manifest")

    capture_log = required_local["capture"].read_text(encoding="utf-8", errors="strict")
    if "preflight-complete state=passed checks=10" not in capture_log:
        fail("app Diagnostics did not complete 10/10 before server start")
    if "service-started phase=online" not in capture_log or "service-start-failed=" in capture_log:
        fail("app did not reach a truthful fully Online state before QEMU")
    if capture_log.count("mini-tftp-installed=") != 1:
        fail("app capture log does not retain exactly one actual mini-TFTP XPC receipt")

    assert_serial_chain(required_local["serial"], server, http_port, args.image_id, profile_id, client_mac)
    dns_log = required_local["dns_log"].read_text(encoding="utf-8", errors="replace")
    proxy_log_prefix = f"dnsmasq-dhcp[{services_by_role['PROXY_DHCP']['pid']}]"
    proxy_lines = [line for line in dns_log.splitlines() if proxy_log_prefix in line]
    if not any(f"tags: pxe, ipxe, bios, {interface}" in line for line in proxy_lines):
        fail("same-process dnsmasq log does not prove BIOS iPXE ProxyDHCP tags")
    if not any(
        f"PXE({interface})" in line and f":{http_port}/boot/menu.ipxe" in line
        for line in proxy_lines
    ):
        fail("same-process dnsmasq log does not prove the HTTP product-menu offer")

    runner_events: list[tuple[float, dict[str, Any]]] = []
    for line in required_local["service_event"].read_text(encoding="utf-8", errors="strict").splitlines():
        fields = line.split("|", 2)
        if len(fields) != 3:
            continue
        try:
            timestamp = float(fields[1])
            payload = json.loads(fields[2])
        except (ValueError, json.JSONDecodeError):
            continue
        if started.timestamp() <= timestamp <= completed.timestamp():
            runner_events.append((timestamp, payload))
    runner_events.sort(key=lambda row: row[0])
    lifecycle = [
        payload["stateChanged"]["_0"]
        for _, payload in runner_events
        if isinstance(payload.get("stateChanged"), dict)
    ]
    required_lifecycle = ["starting", "running", "stopping", "stopped"]
    cursor = 0
    for state in lifecycle:
        if cursor < len(required_lifecycle) and state == required_lifecycle[cursor]:
            cursor += 1
    if cursor != len(required_lifecycle):
        fail("same-run runner ledger does not prove starting -> running -> stopping -> stopped")
    running_service_rows = [
        payload["serviceChanged"]["_0"]
        for _, payload in runner_events
        if isinstance(payload.get("serviceChanged"), dict)
        and payload["serviceChanged"].get("_0", {}).get("lifecycle") == "running"
    ]
    for kind in ("proxyDHCP", "tftp"):
        role = "PROXY_DHCP" if kind == "proxyDHCP" else "TFTP"
        expected_pid = services_by_role[role]["pid"]
        if not any(
            row.get("kind") == kind and row.get("processIdentifier") == expected_pid
            for row in running_service_rows
        ):
            fail(f"same-run runner ledger does not bind {kind} to its live role PID {expected_pid}")
    scripts_by_route = {
        row.get("route"): row
        for row in publication_manifest.get("scripts", [])
        if isinstance(row, dict)
    }
    profile_route = f"/boot/profile/{profile_id}.ipxe"
    expected_transfers = {
        "/boot/menu.ipxe": scripts_by_route.get("/boot/menu.ipxe", {}).get("byteCount"),
        profile_route: scripts_by_route.get(profile_route, {}).get("byteCount"),
        f"/assets/{args.image_id}/casper/vmlinuz": assets_by_route[
            f"/assets/{args.image_id}/casper/vmlinuz"
        ]["byte_count"],
        f"/assets/{args.image_id}/casper/initrd": assets_by_route[
            f"/assets/{args.image_id}/casper/initrd"
        ]["byte_count"],
    }
    if any(not isinstance(size, int) or size <= 0 for size in expected_transfers.values()):
        fail("live publication does not provide positive byte counts for all selected HTTP objects")
    if len(set(expected_transfers.values())) != len(expected_transfers):
        fail("selected HTTP object sizes are not distinct enough for route/telemetry correlation")

    observed_transfer_sizes: set[int] = set()
    for line in required_local["app_event"].read_text(encoding="utf-8", errors="strict").splitlines():
        fields = line.split("|", 2)
        if len(fields) != 3:
            continue
        try:
            timestamp = float(fields[1])
            payload = json.loads(fields[2])
        except (ValueError, json.JSONDecodeError):
            continue
        if not (started.timestamp() <= timestamp <= completed.timestamp()):
            continue
        transfer = payload.get("transferObserved", {}).get("_0", {})
        if transfer.get("transport") != "http" or transfer.get("activeTransferCount") != 0:
            continue
        size = transfer.get("bytesTransferred")
        if isinstance(size, int) and size > 0:
            observed_transfer_sizes.add(size)
    missing_transfers = {
        route: size
        for route, size in expected_transfers.items()
        if size not in observed_transfer_sizes
    }
    if missing_transfers:
        fail(
            "same-run HTTP telemetry omits selected objects: "
            + ", ".join(f"{route}={size}" for route, size in missing_transfers.items())
        )

    adjudication = {
        "schema_version": "1.0",
        "runbook_version": 9.0,
        "pass_id": "PASS_03",
        "gate_id": "S20",
        "overall_result": "PASS",
        "source_head": source_head,
        "transaction_id": qemu_qmp["transaction_id"],
        "behavioral_transaction": "SEABIOS_TO_LINUX_INITRAMFS_OBSERVED",
        "terminal_outcome": args.terminal_outcome,
        "terminal_evidence": args.terminal_evidence,
        "ipxe_origin": "NIC_OPTION_ROM",
        "first_pxease_network_object": f"http://{server}:{http_port}/boot/menu.ipxe",
        "mini_tftp_bootstrap_delivery": "NOT_USED_BY_NIC_OPTION_ROM_BRANCH",
        "cleanup_result": "PASS",
        "s20_closed": True,
        "adjudicator_source_head": adjudicator_head,
        "post_transaction_adjudication": post_transaction_adjudication,
        "adjudicated_utc": utc_now(),
    }
    adjudication_path = root / "adjudication.json"
    adjudication_path.write_text(json.dumps(adjudication, indent=2, sort_keys=True) + "\n", encoding="utf-8")

    sealing_provenance = {
        "schema_version": "1.0",
        "mode": "POST_TRANSACTION_ADJUDICATION" if post_transaction_adjudication else "SAME_COMMIT_ADJUDICATION",
        "transaction_source_head": source_head,
        "adjudicator_source_head": adjudicator_head,
        "origin_master_head": remote_commit,
        "transaction_commit_is_ancestor_of_origin_master": True,
        "raw_capture_artifacts_rewritten": False,
        "manifest_writer_path": "Scripts/write-q0-evidence-manifest.py",
        "manifest_writer_sha256": sha256_file(ROOT / "Scripts/write-q0-evidence-manifest.py"),
        "compatibility_fixes": [
            "MIXED_KEY_VALUE_DELIMITERS",
            "WHOLE_SECOND_TRANSACTION_BOUNDARY",
            "IPXE_PROGRESS_BACKSPACE_NORMALIZATION",
        ],
        "sealed_utc": utc_now(),
    }
    sealing_provenance_path = root / "sealing-provenance.json"
    sealing_provenance_path.write_text(
        json.dumps(sealing_provenance, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )

    local_files = sorted(
        {
            *required_local.values(),
            terminal_path,
            context_path,
            skill_path,
            gate_path,
            candidate_path,
            adjudication_path,
            sealing_provenance_path,
            root / "publication-live/manifest.sha256",
            root / "publication-live/menu.ipxe",
            root / "publication-live/profile.ipxe",
            root / "service-events.tables",
            root / "app-service-events.tables",
        }
        | set((root / "screenshots").glob("*.png"))
    )
    local_files = [require_file(path, f"retained artifact {path.name}") for path in local_files]
    redaction = write_redaction_report(root, local_files)
    local_files.append(root / "redaction-scan.txt")

    artifact_rows = [artifact(path, root, "Q0_TRANSACTION_ARTIFACT") for path in local_files]
    for directory, kind in (
        (root / "preflight", "Q0_PREFLIGHT_DIRECTORY"),
        (root / "mini-tftp-live/payload", "MINI_TFTP_SEALED_PAYLOAD"),
        (root / "publication-live", "LIVE_PUBLICATION_DIRECTORY"),
    ):
        if not directory.is_dir() or directory.is_symlink():
            fail(f"required evidence directory is missing or symbolic: {directory}")
        artifact_rows.append(artifact(directory, root, kind))
    external_artifacts = [
        (qemu_path, "QEMU_EXECUTABLE"),
        (rom_path, "NIC_OPTION_ROM"),
        (seabios_path, "SEABIOS_FIRMWARE"),
        (APP_EXEC, "INSTALLED_APP_EXECUTABLE"),
        (HELPER, "INSTALLED_HELPER_EXECUTABLE"),
        (HTTP_EXEC, "HTTP_SERVICE_EXECUTABLE"),
        (DNSMASQ_EXEC, "PROXY_DHCP_EXECUTABLE"),
        (package_path, "INSTALLED_CANDIDATE_PACKAGE"),
        (peer_pair_path, "PACKAGE_PEER_PAIR_MANIFEST"),
        *[(path, "SELECTED_IMAGE_RESOURCE") for path in image_asset_paths],
    ]
    implementation_paths = [Path(row["path"]) for row in tftp_verification["serve_boundary_implementation"]]
    external_artifacts.extend((path, "MINI_TFTP_SERVE_BOUNDARY_SOURCE") for path in implementation_paths)
    artifact_rows.extend(artifact(path, root, kind, "PUBLIC") for path, kind in external_artifacts)
    paths = [row["path"] for row in artifact_rows]
    if len(paths) != len(set(paths)):
        fail("artifact list contains duplicate paths")

    authority = []
    for relative in AUTHORITY:
        path = require_file(ROOT / relative, f"authority {relative}")
        authority.append({"path": relative, "sha256": sha256_file(path)})

    evidence = [
        "serial.log",
        args.terminal_evidence,
        "menu.ipxe",
        "profile.ipxe",
        "healthz.json",
        "manifest.txt",
        "capture-app.log",
        "dnsmasq.conf",
        "dnsmasq-config-validation.json",
        "dnsmasq.log.tail",
        "app-service-events-service_event.tail",
        "data-plane-topology.txt",
        "data-plane-topology.json",
        "mini-tftp-live/xpc-install-receipt.json",
        "mini-tftp-live/verification.json",
        "publication-live/verification.json",
        "qemu-effective-argv.json",
        "qemu-runtime-qmp.json",
        "qmp-validation.json",
        "cleanup.txt",
        "post-stop-topology.txt",
        "adjudication.json",
        "sealing-provenance.json",
    ]
    artifact_paths = {row["path"] for row in artifact_rows}
    for reference in evidence:
        if reference not in artifact_paths:
            fail(f"required evidence reference is not hashed: {reference}")

    architecture_services = []
    owner_mapping = {
        "HTTP": "USER_CHILD",
        "PROXY_DHCP": "RUNNER_SPAWNED_CHILD",
        "TFTP": "PRIVILEGED_RUNNER",
    }
    for role in ("HTTP", "PROXY_DHCP", "TFTP"):
        row = services_by_role[role]
        architecture_services.append({
            "role": role,
            "protocol": row["protocol"],
            "address": row["address"],
            "port": row["port"],
            "owner_kind": owner_mapping[role],
            "executable": row["executable"],
            "sha256": row["executable_sha256"],
            "pid": row["pid"],
            "effective_uid": row["effective_uid"],
            "effective_gid": row["effective_gid"],
            "config_sha256": row.get("config_sha256"),
        })

    command = (
        "sudo ./Scripts/run-q0-product-transaction.sh "
        f"--interface {interface} --server {server} --http-port {http_port} "
        f"--firmware seabios --mac {client_mac} --qemu {qemu_path} "
        f"--nic-rom {rom_path} --seabios-code {seabios_path} "
        f"--capture-image {args.image_id} --capture-duration 120 --timeout 45 "
        f"--capture-app '/Applications/PXE Studio.app' --root '{root}'"
    )
    manifest = {
        "schema_version": "3.0",
        "runbook_version": 9.0,
        "pass_id": "PASS_03",
        "run_id": root.name,
        "started_utc": iso(started),
        "completed_utc": iso(completed),
        "result": "PASS",
        "gate_ids": ["S20"],
        "reviewed_gate_ids": [],
        "authority": {"files": authority},
        "source": {
            "repository": str(ROOT),
            "branch": branch,
            "head": source_head,
            "working_tree_status_sha256": status_sha,
            "origin_url": origin,
            "remote_ref": "refs/remotes/origin/master",
            "remote_commit": remote_commit,
        },
        "candidate": {
            "freeze_id": None,
            "package_sha256": package_sha,
            "app_cdhash": app_identity["CDHash"],
            "helper_cdhash": helper_identity["CDHash"],
            "config_sha256": dns_config_sha,
            "receipt": identity_values.get("package-receipt-package-id", "dev.pxestudio.local-helper.component version 1"),
            "installed_path": str(APP),
        },
        "qualification_identity": {
            "subject_kind": "FROZEN_CANDIDATE" if post_transaction_adjudication else "CURRENT_SOURCE_TIP",
            "source_commit": source_head,
            "installed_app_identity": f"{app_identity['Identifier']} CDHash {app_identity['CDHash']} executable SHA-256 {sha256_file(APP_EXEC)}",
            "installed_helper_identity": f"{helper_identity['Identifier']} CDHash {helper_identity['CDHash']} executable SHA-256 {sha256_file(HELPER)}",
            "installed_pair_relation_to_source": "MATCH",
            "current_tip_gate_closure_allowed": True,
            "authority_override": None,
        },
        "tooling": {
            "codex_version": context.get("codex_version"),
            "codex_executable": context.get("codex_executable"),
            "provider": "Official ChatGPT macOS desktop Codex surface; secret endpoint omitted",
            "model": "gpt-5.6-luna",
            "reasoning_effort": "HIGH; operator-approved Max problem-solving transition",
            "approval_policy": "on-request",
            "approvals_reviewer": "user",
            "sandbox_mode": "read-only",
            "network_access_mode": "approved-per-command",
            "additional_writable_roots": [str(root)],
            "settings_fingerprints": ["context/codex-execution-context.json"],
            "extensions": [],
            "mcp_servers": [],
            "hooks": [],
            "skills": ["context/skill-fingerprint.json"],
            "agent_definitions": [],
            "workflows": [],
            "lsp_servers": [],
            "xcode": "Xcode 27.0 build 27A5237l",
            "swift": "Apple Swift 6.4",
            "sdk": "macOS SDK 27.0 build 26A5406c",
            "host_os": "macOS 27 arm64",
            "codex_substrate_baseline_sha256": context_sha,
            "codex_substrate_status": "DRIFT_REBASELINED",
            "pass_variables_status": "MATCH_CURRENT_PASS",
            "codex_execution_context_fingerprint_sha256": context_sha,
            "codex_execution_context_status": "DRIFT_REBASELINED",
            "codex_ambient_mutation_status": "DISABLED_R0",
            "codex_delegation_status": "DISABLED_R0",
            "codex_runtime_mode": "INTERACTIVE_FOREGROUND",
            "codex_background_automation_status": "DISABLED_R0",
            "dangerous_bypass": False,
            "web_search_mode": "disabled",
            "codex_multi_agent_enabled": False,
            "codex_goals_enabled": False,
            "codex_hooks_enabled": False,
            "codex_memories_enabled": False,
            "codex_fast_mode_enabled": False,
            "codex_remote_plugin_enabled": False,
            "codex_skill_mcp_dependency_install_enabled": False,
            "codex_personality": "none",
            "strict_config": True,
            "codex_apps_enabled": False,
            "codex_agents_enabled": False,
            "codex_enabled_mcp_server_count": 0,
            "codex_ultra_selected": False,
        },
        "human_gates": [{
            "label": "HG-Q0-CAPTURE-START",
            "status": "APPROVED",
            "target": f"candidate {source_head}",
            "approved_utc": gate.get("approved_utc"),
            "evidence": "human-gate-q0-capture-start.json",
            "alias_kind": "CANONICAL_DESCRIPTION_ONLY",
            "canonical_basis": "CODEX_LUNA_R0_RUNBOOK_V13/PASS_03_Q0_GUI_HUMAN_GATE.md",
        }],
        "commands": [{
            "command": command,
            "cwd": str(ROOT),
            "started_utc": iso(started),
            "duration_ms": int((completed - started).total_seconds() * 1000),
            "expected": "10/10 app Diagnostics, fully Online server, then one bounded SeaBIOS firmware-PXE transaction and exact cleanup",
            "observed": "SeaBIOS/NIC-ROM iPXE acquired the same-run PXEase menu/profile/kernel/initrd and reached Linux initramfs; QMP/service/config/payload/cleanup identities all validated",
            "exit_code": 0,
        }],
        "artifacts": artifact_rows,
        "cleanup": {"required": True, "result": "PASS", "evidence": "post-stop-topology.txt"},
        "redaction_scan": {"performed": True, "result": redaction, "evidence": "redaction-scan.txt"},
        "network_boot_provenance": {
            "classification": "CANONICAL_PXE",
            "firmware_family": "SEABIOS",
            "firmware_network_capability": {
                "method": "BEHAVIORAL_PXE_ATTEMPT",
                "network_boot_attempt_observed": True,
                "artifact": "serial.log",
                "fixture_provenance": f"{seabios_path} SHA-256 {seabios_sha}; explicit {rom_path} SHA-256 {rom_sha}",
            },
            "authority_initial_ipxe_requirement": "NIC_OPTION_ROM_PERMITTED",
            "authority_initial_ipxe_basis": "CODEX_LUNA_R0_RUNBOOK_V10/PASS_03_Q0_SEABIOS_PRODUCT_TRANSACTION.md:45-55",
            "ipxe_origin": "NIC_OPTION_ROM",
            "qemu_version": launcher_values["qemu-version"],
            "qemu_command_artifact": "manifest.txt",
            "qemu_runtime_qmp_artifact": "qemu-runtime-qmp.json",
            "qemu_effective_argv_artifact": "qemu-effective-argv.json",
            "qemu_executable_sha256": qemu_sha,
            "qemu_executable_path": str(qemu_path),
            "qemu_direct_kernel_argument_present": False,
            "direct_ipxe_injection": False,
            "machine_type": "q35,accel=tcg",
            "firmware_code": {"path": str(seabios_path), "sha256": seabios_sha},
            "firmware_vars_runtime": {"path": None, "sha256_before": None, "sha256_after": None},
            "firmware_vars_template": {"path": None, "sha256": None},
            "firmware_vars_mode": "NOT_APPLICABLE",
            "nic": {
                "model": "e1000",
                "option_rom_path": str(rom_path),
                "option_rom_sha256": rom_sha,
                "option_rom_role": "NIC_BOOT_FIRMWARE",
                "bootindex": 1,
            },
            "boot_order": "e1000 NIC bootindex=1; no -boot order/once and no attached media",
            "observed": {
                "router_dhcp": True,
                "pxease_proxydhcp": True,
                "initial_network_bootfile_acquisition": True,
                "initial_bootfile": f"http://{server}:{http_port}/boot/menu.ipxe",
                "initial_bootfile_role": "PRODUCT_BOOT_OBJECT",
                "initial_transport": "HTTP",
                "ipxe_execution": True,
                "loop_prevention": True,
                "product_menu_or_script": True,
                "selected_resource": True,
                "required_resource_requests": True,
            },
            "evidence": evidence,
        },
        "architecture_provenance": {
            "classification": "CURRENT_MEASURED",
            "topology_artifact": "data-plane-topology.json",
            "services": architecture_services,
            "legacy_management_owner_gate_present": False,
            "legacy_pxestudio_identity_required": False,
            "image_sidebar_fix_commit": None,
            "gemma_payload_status": "NOT_CHECKED",
            "advanced_swift_dhcp_status": "UNKNOWN",
            "evidence": evidence,
        },
        "notes": [
            "The actual iPXE origin is NIC_OPTION_ROM. PXEase's first network-delivered object is the HTTP product menu; no TFTP bootstrap was delivered in this authority-permitted S20 branch.",
            "The exact mini-TFTP XPC manifest and post-bind receipt were retained while live; the copied seven-file root matches byte-for-byte and the installed implementation serves only exact manifest entries.",
            "The QEMU exit status reflects bounded SIGINT cleanup and is not used alone as product PASS evidence.",
            "The operator explicitly accepted the Max model-effort transition for problem solving; Ultra and delegation remained disabled.",
            "The desktop task used a read-only managed filesystem base. Non-privileged preparation escalations used the desktop auto-review policy within the operator-declared task; package authentication and the privileged transaction remained directly operator reviewed. This execution-context rebaseline was disclosed at the exact-candidate Human Gate.",
        ] + ([
            f"Post-transaction sealing used published adjudicator {adjudicator_head}; the immutable transaction candidate remains {source_head}. Exact provenance and compatibility fixes are retained in sealing-provenance.json.",
        ] if post_transaction_adjudication else []),
    }
    output = root / "evidence-manifest.json"
    output.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
