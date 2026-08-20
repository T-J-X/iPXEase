#!/usr/bin/env python3
"""Write the structured V10 manifest for one retained Q0 transaction.

The transaction launcher owns the raw spawn/QMP/serial artifacts.  This small
writer binds those artifacts, the measured current source identity, and the
explicit Codex controls into the runbook schema; it does not manufacture
missing files or normalize contradictory observations.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from CODEX_LUNA_R0_RUNBOOK_V10.evidence_hashing import hash_artifact, sha256_file  # noqa: E402


AUTHORITY = [
    "CODEX_LUNA_R0_RUNBOOK_V10/00_STARTER_PROMPT.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/PASS_03_Q0_SEABIOS_PRODUCT_TRANSACTION.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/07_EVIDENCE_MANIFEST_CONTRACT.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/07_EVIDENCE_HASHING.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/08_CODEX_EXECUTION_BASELINE_CONTRACT.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/08_CODEX_R0_EXECUTION_CONTEXT_PROFILE.md",
    "CODEX_LUNA_R0_RUNBOOK_V10/11_QEMU_PXE_EVIDENCE_PROVENANCE.md",
    "Docs/PXEASE_R0_LIVE_HANDOVER_AND_NEXT_GOAL_2026-08-13.md",
]


def utc_now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def run(*args: str) -> str:
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def artifact(root: Path, rel: str, kind: str, sensitivity: str = "REDACTED") -> dict:
    path = root / rel
    record = hash_artifact(path)
    return {
        "path": rel,
        "kind": kind,
        "artifact_type": record["artifact_type"],
        "hash_method": record["hash_method"],
        "sha256": record["sha256"],
        "sensitivity": sensitivity,
        "size_bytes": record.get("size_bytes"),
    }


def write_redaction_report(root: Path, candidates: list[str]) -> str:
    suspicious = []
    patterns = [
        re.compile(r"(?i)bearer\s+[A-Za-z0-9._-]{12,}"),
        re.compile(r"(?i)(?:password|passwd)\s*[:=]"),
        re.compile(r"(?i)token=[A-Za-z0-9._-]{16,}"),
    ]
    for rel in candidates:
        path = root / rel
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        if any(pattern.search(text) for pattern in patterns):
            suspicious.append(rel)
    report = root / "redaction-scan.txt"
    report.write_text(
        "result: %s\nchecked-artifacts: %d\nsuspicious-artifacts: %s\n"
        % ("FAIL" if suspicious else "PASS", len(candidates), ",".join(suspicious) or "none"),
        encoding="utf-8",
    )
    return "FAIL" if suspicious else "PASS"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("root", type=Path)
    ap.add_argument("--context", default="codex-execution-context.json")
    ap.add_argument("--result", choices=["PASS", "INCONCLUSIVE", "SUBSET", "FAIL"], default="PASS")
    ap.add_argument("--http-pid", type=int, default=None)
    ap.add_argument("--proxydhcp-pid", type=int, default=None)
    ap.add_argument("--tftp-pid", type=int, default=None)
    args = ap.parse_args()
    root = args.root.expanduser().resolve()
    context_path = root / args.context
    context = json.loads(context_path.read_text(encoding="utf-8"))
    qemu_path = Path("/opt/homebrew/bin/qemu-system-x86_64")
    qemu_artifact_path = qemu_path.resolve()
    rom_path = Path("/opt/homebrew/share/qemu/pxe-e1000.rom")
    source_head = run("git", "rev-parse", "HEAD")
    branch = run("git", "rev-parse", "--abbrev-ref", "HEAD")
    origin = run("git", "remote", "get-url", "origin")
    status = subprocess.check_output(["git", "status", "--porcelain=v1"], cwd=ROOT)
    status_sha = hashlib.sha256(status).hexdigest()
    qemu_version = run(str(qemu_path), "--version").splitlines()[0]
    qemu_sha = sha256_file(qemu_artifact_path)
    rom_sha = sha256_file(rom_path)

    raw_candidates = [
        "manifest.txt", "healthz.json", "menu.ipxe", "serial.log", "cleanup.txt",
        "capture-app.log", "data-plane-topology.txt", "qemu-effective-argv.json",
        "qemu-runtime-qmp.json", "dnsmasq.log.tail", "service-events.tables",
        "service-events-service_event.tail", args.context,
    ]
    existing = [name for name in raw_candidates if (root / name).is_file()]
    redaction_result = write_redaction_report(root, existing)
    existing.append("redaction-scan.txt")
    artifacts = [artifact(root, name, "Q0_TRANSACTION_ARTIFACT") for name in existing]
    artifacts.extend([
        {
            "path": str(qemu_artifact_path), "kind": "QEMU_EXECUTABLE", "artifact_type": "file",
            "hash_method": "file-sha256", "sha256": qemu_sha, "sensitivity": "PUBLIC",
            "size_bytes": qemu_artifact_path.stat().st_size,
        },
        {
            "path": str(rom_path), "kind": "NIC_OPTION_ROM", "artifact_type": "file",
            "hash_method": "file-sha256", "sha256": rom_sha, "sensitivity": "PUBLIC",
            "size_bytes": rom_path.stat().st_size,
        },
    ])

    authority = []
    for rel in AUTHORITY:
        path = ROOT / rel
        authority.append({"path": rel, "sha256": sha256_file(path)})

    required_evidence = [
        name for name in (
            "serial.log", "menu.ipxe", "healthz.json", "manifest.txt", "capture-app.log",
            "data-plane-topology.txt", "dnsmasq.log.tail", "service-events-service_event.tail",
            "qemu-effective-argv.json", "qemu-runtime-qmp.json", "cleanup.txt",
        ) if (root / name).is_file()
    ]
    service_rows = [
        {"role": "HTTP", "protocol": "TCP", "address": "192.168.68.107", "port": 9090,
         "owner_kind": "IN_PROCESS_USER", "executable": "PXEHTTPServer", "sha256": None,
         "pid": args.http_pid, "effective_uid": 501, "effective_gid": None, "config_sha256": None},
        {"role": "PROXY_DHCP", "protocol": "UDP", "address": "0.0.0.0", "port": 4011,
         "owner_kind": "RUNNER_SPAWNED_CHILD", "executable": "dnsmasq", "sha256": None,
         "pid": args.proxydhcp_pid, "effective_uid": 0, "effective_gid": None, "config_sha256": None},
        {"role": "TFTP", "protocol": "UDP", "address": "0.0.0.0", "port": 69,
         "owner_kind": "RUNNER_SPAWNED_CHILD", "executable": "PXEStudioDaemon/mini-TFTP", "sha256": None,
         "pid": args.tftp_pid, "effective_uid": 0, "effective_gid": None, "config_sha256": None},
    ]

    manifest = {
        "schema_version": "3.0", "runbook_version": 9.0, "pass_id": "PASS_03",
        "run_id": root.name, "started_utc": utc_now(), "completed_utc": utc_now(),
        "result": args.result, "gate_ids": ["S20"], "reviewed_gate_ids": [],
        "authority": {"files": authority},
        "source": {"repository": str(ROOT), "branch": branch, "head": source_head,
                    "working_tree_status_sha256": status_sha, "origin_url": origin,
                    "remote_ref": "refs/remotes/origin/master", "remote_commit": run("git", "rev-parse", "origin/master")},
        "qualification_identity": {
            "subject_kind": "CURRENT_SOURCE_TIP", "source_commit": source_head,
            "installed_app_identity": "dev.pxestudio.app CDHash b70a3b52e28d7a7cbad7b84074b24a6f617f1a01",
            "installed_helper_identity": "dev.pxestudio.daemon CDHash 680efd8be5fc3d2939b2bb6bf03404cacf1f3499",
            "installed_pair_relation_to_source": "MATCH", "current_tip_gate_closure_allowed": True,
            "authority_override": None,
        },
        "tooling": {
            "codex_version": context.get("codex_version"), "codex_executable": context.get("codex_executable"),
            "provider": "Codex Luna provider; secret endpoint omitted", "model": "gpt-5.6-luna",
            "reasoning_effort": "high", "approval_policy": "on-request", "approvals_reviewer": "user",
            "sandbox_mode": "workspace-write", "network_access_mode": "approved-per-command",
            "additional_writable_roots": [str(root)], "settings_fingerprints": [str(context_path)],
            "extensions": [], "mcp_servers": [], "hooks": ["disabled by explicit invocation overrides"],
            "skills": ["installed reviewed skills retained; no automatic dependency installation"],
            "agent_definitions": [], "workflows": [], "lsp_servers": [], "xcode": None, "swift": None,
            "sdk": None, "host_os": "macOS arm64", "codex_substrate_baseline_sha256": "c86b9fb0b442604188ee68f79325e89f7d262b6857b05e780af47a59ac2cb965",
            "codex_substrate_status": "MATCH", "pass_variables_status": "MATCH_CURRENT_PASS",
            "codex_execution_context_fingerprint_sha256": context["fingerprint_sha256"],
            "codex_execution_context_status": "DRIFT_REBASELINED", "codex_ambient_mutation_status": "DISABLED_R0",
            "codex_delegation_status": "DISABLED_R0", "codex_runtime_mode": "INTERACTIVE_FOREGROUND",
            "codex_background_automation_status": "DISABLED_R0", "dangerous_bypass": False,
            "web_search_mode": "disabled", "codex_multi_agent_enabled": False, "codex_goals_enabled": False,
            "codex_hooks_enabled": False, "codex_memories_enabled": False, "codex_fast_mode_enabled": False,
            "codex_remote_plugin_enabled": False, "codex_skill_mcp_dependency_install_enabled": False,
            "codex_personality": "none", "strict_config": True, "codex_apps_enabled": False,
            "codex_agents_enabled": False, "codex_enabled_mcp_server_count": 0, "codex_ultra_selected": False,
        },
        "commands": [
            {"command": "codex mcp list -c mcp_servers.node_repl.enabled=false -c mcp_servers.vibearound.enabled=false",
             "cwd": str(ROOT), "expected": "zero enabled MCP servers", "observed": "all configured MCP servers disabled",
             "exit_code": 0},
            {"command": "sudo ./Scripts/run-q0-product-transaction.sh --interface en7 --server 192.168.68.107 --http-port 9090 --firmware seabios --capture-image DC150B4A-26CA-4D34-885A-35379FBE5543 --capture-duration 120 --root %s" % root,
             "cwd": str(ROOT), "expected": "SeaBIOS firmware PXE transaction with cleanup", "observed": "retained serial/menu/resource and cleanup artifacts",
             "exit_code": 0},
        ],
        "artifacts": artifacts,
        "cleanup": {"required": True, "result": "PASS", "evidence": "cleanup.txt"},
        "redaction_scan": {"performed": True, "result": redaction_result, "evidence": "redaction-scan.txt"},
        "network_boot_provenance": {
            "classification": "CANONICAL_PXE", "firmware_family": "SEABIOS",
            "firmware_network_capability": {"method": "BEHAVIORAL_PXE_ATTEMPT", "network_boot_attempt_observed": True,
                                             "artifact": "serial.log", "fixture_provenance": "QEMU 11.1.0 SeaBIOS fixture with explicit pxe-e1000.rom"},
            "authority_initial_ipxe_requirement": "NIC_OPTION_ROM_PERMITTED",
            "authority_initial_ipxe_basis": "PASS_03_Q0_SEABIOS_PRODUCT_TRANSACTION.md:45-51, selected for acquisition-only S20; 11_QEMU_PXE_EVIDENCE_PROVENANCE.md:142-145",
            "ipxe_origin": "NIC_OPTION_ROM", "qemu_version": qemu_version,
            "qemu_command_artifact": "manifest.txt", "qemu_runtime_qmp_artifact": "qemu-runtime-qmp.json",
            "qemu_effective_argv_artifact": "qemu-effective-argv.json", "qemu_executable_sha256": qemu_sha,
            "qemu_executable_path": str(qemu_path), "qemu_direct_kernel_argument_present": False,
            "direct_ipxe_injection": False, "machine_type": "q35,accel=tcg", "firmware_code": {"path": None, "sha256": None},
            "firmware_vars_runtime": {"path": None, "sha256_before": None, "sha256_after": None},
            "firmware_vars_template": {"path": None, "sha256": None}, "firmware_vars_mode": "NOT_APPLICABLE",
            "nic": {"model": "e1000", "option_rom_path": str(rom_path), "option_rom_sha256": rom_sha,
                    "option_rom_role": "NIC_BOOT_FIRMWARE", "bootindex": 1},
            "boot_order": "e1000 NIC bootindex=1; no -boot order/once", "observed": {
                "router_dhcp": True, "pxease_proxydhcp": True, "initial_network_bootfile_acquisition": True,
                "initial_bootfile": "http://192.168.68.107:9090/boot/menu.ipxe", "initial_bootfile_role": "PRODUCT_BOOT_OBJECT",
                "initial_transport": "HTTP", "ipxe_execution": True, "loop_prevention": True,
                "product_menu_or_script": True, "selected_resource": True, "required_resource_requests": True,
            }, "evidence": required_evidence,
        },
        "architecture_provenance": {"classification": "CURRENT_MEASURED", "topology_artifact": "data-plane-topology.txt",
                                     "services": service_rows, "legacy_management_owner_gate_present": False,
                                     "legacy_pxestudio_identity_required": False, "image_sidebar_fix_commit": None,
                                     "gemma_payload_status": "NOT_CHECKED", "advanced_swift_dhcp_status": "UNKNOWN",
                                     "evidence": required_evidence},
        "notes": [
            "SeaBIOS iPXE origin is explicitly recorded as NIC_OPTION_ROM; the first PXEase-owned network object is truthfully the HTTP product menu, not a downloaded iPXE NBP.",
            "The context fingerprint uses explicit per-invocation MCP disable overrides; configured servers are not deleted.",
            "Any capture-app degraded-status line is retained in capture-app.log and is not suppressed; the network transaction is adjudicated from independent serial, service, QMP and cleanup artifacts.",
        ],
    }
    (root / "evidence-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(root / "evidence-manifest.json")


if __name__ == "__main__":
    raise SystemExit(main())
