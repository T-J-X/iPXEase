#!/bin/zsh
set -euo pipefail

project_root="${0:A:h:h}"
evidence_base="${PXE_Q2_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}"
explicit_root=""

usage() {
  cat <<'EOF'
Usage:
  run-q2-compatibility-workflow.sh [options] matrix [evidence_root]
  run-q2-compatibility-workflow.sh [options] preflight [evidence_root]
  run-q2-compatibility-workflow.sh [options] track <track-id> [evidence_root]
  run-q2-compatibility-workflow.sh [options] plan [evidence_root]
  run-q2-compatibility-workflow.sh [options] validate [run_root]
  run-q2-compatibility-workflow.sh [options] all <run_root>

Subcommands:
  matrix    Emit the current Q2 matrix template to stdout and persist it in the evidence root.
  preflight Create an environment manifest in the evidence root.
  track     Emit a per-track execution checklist (ID: Q2-Linux, Q2-Windows, Q2-SB).
  plan      Emit the full Q2 execution plan including command placeholders.
  validate  Verify required files for a candidate Q2 run root.
  all      Create one full evidence-run root by running preflight, plan, and every track command.
  help      Show this help text.

Options:
  --root <dir>    Set explicit evidence root for this invocation.
  --help          Show this help text.

Defaults:
  evidence_root -> ${PXE_Q2_EVIDENCE_BASE:-/Users/terry/Documents/PXE-Evidence}/$(date -u +%Y-%m-%d)/q2-compatibility-$(date -u +%Y%m%dT%H%M%SZ)
EOF
}

json_escape() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  value="${value//$'\t'/\\t}"
  value="${value//$'\r'/}"
  value="${value//$'\n'/\\n}"
  printf '%s' "$value"
}

emit_json_array() {
  local -a values=("${(@)@}")
  local total="${#values[@]}"
  local idx=0
  local value

  for value in "${values[@]}"; do
    idx=$(( idx + 1 ))
    if (( idx < total )); then
      echo "    \"$(json_escape "$value")\","
    else
      echo "    \"$(json_escape "$value")\""
    fi
  done
}

matrix_template() {
  cat <<'EOF_MATRIX'
track,os_or_recipe,firmware,nic,media_id,recipe_id,expectation,required_artifacts
Q2-Linux,ubuntu-24.04.4-desktop-amd64,UEFI (x86_64, OVMF vars/code ready),e1000 or e1000e,ubuntu-24.04.4-desktop-amd64.iso,ubuntu-24.04.4-desktop-amd64,Installer/live menu rendered then intended entrypoint,Menu artifacts + pcap + console + cleanup evidence
Q2-Windows,windows11-ltsc2024-en-us-amd64-26100.1742-f6b14814.iso,UEFI (x86_64, OVMF) + optional SB off until policy allows,e1000e,windows11-ltsc2024-en-us-amd64-26100.1742-f6b14814.iso,windows11-ltsc2024-en-us-amd64,WinPE + Setup launch with deterministic SMB cleanup,Session menu logs + SMB ownership trace + boot entry proof
Q2-SB,ubuntu-24.04.4-desktop-amd64,OVMF Secure Boot enabled + exact compatible chain,e1000e + approved signed stage chain,ubuntu-24.04.4-desktop-amd64.iso,ubuntu-24.04.4-desktop-amd64-secureboot,EFI chain+initrd reaches intended installer/live entrypoint,Chain provenance + TFTP/HTTP integrity evidence + pcap
EOF_MATRIX
}

write_manifest() {
  local evidence_root="$1"
  mkdir -p "$evidence_root"

  local manifest="$evidence_root/manifest.txt"
  {
    echo "Q2 compatibility workflow preflight"
    echo "date-utc: $(date -u)"
    echo "host: $(hostname)"
    echo "project-root: $project_root"
    echo "git-head: $(git -C "$project_root" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "q2-evidence-root: $evidence_root"
    echo "q2-matrix-source: Docs/validation/Q2_COMPATIBILITY_QUALIFICATION_WORKFLOW_2026-07-31.md"
    if command -v sw_vers >/dev/null 2>&1; then
      echo "macos: $(sw_vers -productVersion)"
    else
      echo "macos: unknown"
    fi
    if command -v qemu-system-x86_64 >/dev/null 2>&1; then
      qemu-system-x86_64 --version | head -n 1
    else
      echo "qemu: missing"
    fi
    if command -v git >/dev/null 2>&1; then
      git -C "$project_root" status --short
    else
      echo "git-status: unavailable"
    fi
  } > "$manifest"
}

write_matrix_file() {
  local evidence_root="$1"
  mkdir -p "$evidence_root"
  matrix_template > "$evidence_root/q2-matrix-template.csv"
}

emit_track() {
  local track_id="$1"
  case "$track_id" in
    Q2-Linux)
      cat <<'EOF'
track: Q2-Linux
goal: Linux compatibility + installer/live entrypoint proof

preconditions:
- exact Ubuntu qualification image currently cached and checksummed in catalog
- OVMF path available under expected firmware location
- network capture policy and physical media workflow authorized

required checks:
- DHCP/boot menu chain in firmware + kernel/initrd entrypoint
- installer/live menu render confirmation (menu or kernel-stage proof)
- no privilege leakage and share/state cleanup after stop
- deterministic evidence names and manifest retention

suggested execution:
1) run ./Scripts/run-phase0-evidence.sh preflight --root <root>/preflight
2) capture required PCAP and/or serial output with the final recipe and firmware
3) stop services, unmount/cleanup, snapshot final state
4) attach evidence in <root>/<track>
EOF
      ;;
    Q2-Windows)
      cat <<'EOF'
track: Q2-Windows
goal: Windows installation/Setup entrypoint proof with SMB read/write governance

preconditions:
- exact LTSC image qualification retained with manifest and WIM metadata
- deterministic SMB share mount workflow and cleanup path reviewed
- firmware path aligned with Q2-Windows matrix entry

required checks:
- WinPE stage launches with session-scoped share and expected startup scripts
- Setup entrypoint reached once in controlled guest environment
- share unmounted/removed before helper detaches mount (no stale permissions)
- all captured traces bound to evidence-root and operation timestamp

suggested execution:
1) run ./Scripts/run-phase0-evidence.sh preflight --root <root>/preflight
2) run the real Q2-Windows matrix boot with controlled VM/physical client
3) snapshot before, during, and after evidence with PCAP/logs
4) attach final route/route-dnsmasq/listener/process traces to <root>/<track>
EOF
      ;;
    Q2-SB)
      cat <<'EOF'
track: Q2-SB
goal: Secure Boot chain-endpoint proof on compatible firmware

preconditions:
- exact signed first-stage iPXE chain candidate provisioned
- CA-2011-compatible hardware/firmware target selected for the attempt
- provisioning host permitted to install/revert one deterministic chain test

required checks:
- full chain provenance and policy match for every stage
- secure boot verification boundary remains explicit in-app
- intended entrypoint reached with same recipe/asset set used for Q2 matrix
- cleanup and rollback proof after attempt

suggested execution:
1) run ./Scripts/run-phase0-evidence.sh preflight --root <root>/preflight
2) execute firmware-compatible chain boot attempt with strict evidence capture
3) verify EFI chain + menu/live entrypoint evidence plus pcap
4) attach signed chain and fallback-reason logs to <root>/<track>
EOF
      ;;
    *)
      echo "unknown track-id: $track_id" >&2
      echo "known tracks: Q2-Linux, Q2-Windows, Q2-SB" >&2
      exit 2
      ;;
  esac
}

write_plan() {
  local evidence_root="$1"
  mkdir -p "$evidence_root"
  cat > "$evidence_root/plan.txt" <<'EOF'
# Q2 Compatibility Gate Plan

Execution must preserve immutable evidence and deterministic evidence_root naming:
`/Users/terry/Documents/PXE-Evidence/<YYYY-MM-DD>/q2-compatibility-<run-id>/`

Ordering:
1. Q2-Linux (baseline UEFI path + firmware-safe cleanup)
2. Q2-Windows (session-scoped SMB + Setup path)
3. Q2-SB (only after compatible firmware chain is physically verified)

For each track:
- run preflight manifest in the same evidence root
- run captures while the event is live
- capture final snapshot and cleanup evidence immediately after stop
- attach manifests (track, media, route, process, listener, shared mount state)
- never change advertised state to qualified until all expected artifacts are attached

Matrix source:
- Docs/validation/Q2_COMPATIBILITY_QUALIFICATION_WORKFLOW_2026-07-31.md
EOF
}

track_folder_name() {
  local track="$1"
  case "$track" in
    Q2-Linux)
      echo "q2-linux"
      ;;
    Q2-Windows)
      echo "q2-windows"
      ;;
    Q2-SB)
      echo "q2-sb"
      ;;
    *)
      return 1
      ;;
  esac
}

run_root_for_track() {
  local track_id="$1"
  local requested_root="$2"

  local folder
  folder="$(track_folder_name "$track_id")"
  if [[ -z "$requested_root" ]]; then
    requested_root="$(track_default_root)"
  fi

  if [[ -d "$requested_root" && -f "$requested_root/manifest.txt" ]]; then
    if [[ "${requested_root:t}" == "$folder" ]]; then
      printf '%s' "$requested_root"
      return 0
    fi
  fi

  if [[ "${requested_root:t}" == "$folder" ]]; then
    printf '%s' "$requested_root"
  else
    printf '%s' "$requested_root/$folder"
  fi
}

track_default_root() {
  printf '%s' "$evidence_base/$(date -u +%Y-%m-%d)/q2-compatibility-$(date -u +%Y%m%dT%H%M%SZ)"
}

default_run_root() {
  printf '%s' "$evidence_base/$(date -u +%Y-%m-%d)/q2-compatibility-$(date -u +%Y%m%dT%H%M%SZ)"
}

run_track_outputs() {
  local track="$1"
  local track_root="$2"
  mkdir -p "$track_root"
  emit_track "$track" > "$track_root/q2-track-${track}.txt"
  {
    echo "track-manifest: Q2 compatibility track output"
    echo "track: $track"
    echo "date-utc: $(date -u)"
    echo "host: $(hostname)"
    echo "project-root: $project_root"
    echo "git-head: $(git -C "$project_root" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "track-output: $track_root/q2-track-${track}.txt"
    echo "evidence-root: $track_root"
  } > "$track_root/track-manifest.txt"
  cp "$track_root/q2-track-${track}.txt" "$track_root/track-checklist.txt"
}

validate_run_root() {
  local run_root="$1"
  local linux_root="$run_root/$(track_folder_name Q2-Linux)"
  local windows_root="$run_root/$(track_folder_name Q2-Windows)"
  local sb_root="$run_root/$(track_folder_name Q2-SB)"

  local -a required_paths=(
    "$run_root/manifest.txt"
    "$run_root/plan.txt"
    "$run_root/q2-matrix-template.csv"
    "$linux_root/track-manifest.txt"
    "$linux_root/track-checklist.txt"
    "$windows_root/track-manifest.txt"
    "$windows_root/track-checklist.txt"
    "$sb_root/track-manifest.txt"
    "$sb_root/track-checklist.txt"
  )

  local -a missing_paths=()
  local ok=0

  for required in "${required_paths[@]}"; do
    if [[ -f "$required" ]]; then
      echo "[pass] $required"
    else
      echo "[missing] $required"
      missing_paths+=("$required")
      ok=$(( ok + 1 ))
    fi
  done

  local manifest_path="$run_root/q2-completion-manifest.json"
  local completion_status
  completion_status="complete"
  if (( ok > 0 )); then
    completion_status="incomplete"
  fi
  mkdir -p "$run_root"

  {
    echo "{"
    echo "  \"qualification\": \"scaffold-only\","
    echo "  \"run_root\": \"$(json_escape "$run_root")\","
    echo "  \"status\": \"$(json_escape "$completion_status")\","
    echo "  \"required_paths\": ["
    emit_json_array "${required_paths[@]}"
    echo "  ],"
    echo "  \"missing_paths\": ["
    emit_json_array "${missing_paths[@]}"
    echo "  ]"
    echo "}"
  } > "$manifest_path"

  echo "completion-manifest: $manifest_path"
  echo "checked run_root: $run_root"
  echo "status: $completion_status (scaffold-only; does not qualify a live PXE client, WinPE/Setup, SMB, or installation outcome)"
  if (( ok > 0 )); then
    return 2
  fi

  return 0
}

main() {
  local -a positional=()
  while (( $# )); do
    case "$1" in
      --root)
        explicit_root="$2"
        shift 2
        ;;
      --help|-h|help)
        usage
        exit 0
        ;;
      --*)
        usage
        echo
        echo "unknown option: $1"
        exit 2
        ;;
      *)
        positional+=("$1")
        shift
        ;;
    esac
  done

  local command="${positional[1]-help}"
  local evidence_root=""
  local default_root
  default_root="$(default_run_root)"

  case "$command" in
    matrix)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      mkdir -p "$evidence_root"
      matrix_template | tee "$evidence_root/q2-matrix-template.csv"
      echo "evidence_root: $evidence_root"
      ;;
    preflight)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      write_manifest "$evidence_root"
      write_matrix_file "$evidence_root"
      echo "evidence_root: $evidence_root"
      echo "manifest: $evidence_root/manifest.txt"
      echo "matrix-template: $evidence_root/q2-matrix-template.csv"
      ;;
    track)
      local track="${positional[2]-}"
      if [[ -z "$track" ]]; then
        usage
        echo
        echo "track requires a track-id: Q2-Linux | Q2-Windows | Q2-SB"
        exit 2
      fi
      if [[ -n "${positional[3]-}" ]]; then
        evidence_root="$(run_root_for_track "$track" "${positional[3]}")"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$(run_root_for_track "$track" "$explicit_root")"
      else
        evidence_root="$(run_root_for_track "$track" "$default_root")"
      fi

      run_track_outputs "$track" "$evidence_root"
      echo "track: $track"
      echo "track-root: $evidence_root"
      echo "track-manifest: $evidence_root/track-manifest.txt"
      echo "track-checklist: $evidence_root/q2-track-${track}.txt"
      ;;
    plan)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      write_plan "$evidence_root"
      write_matrix_file "$evidence_root"
      matrix_template | cat -n
      echo
      echo "plan: $evidence_root/plan.txt"
      echo "matrix-template: $evidence_root/q2-matrix-template.csv"
      ;;
    all)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        evidence_root="$default_root"
      fi
      mkdir -p "$evidence_root"
      write_manifest "$evidence_root"
      write_matrix_file "$evidence_root"
      write_plan "$evidence_root"
      run_track_outputs "Q2-Linux" "$evidence_root/q2-linux"
      run_track_outputs "Q2-Windows" "$evidence_root/q2-windows"
      run_track_outputs "Q2-SB" "$evidence_root/q2-sb"

      echo "run-root: $evidence_root"
      echo "matrix-template: $evidence_root/q2-matrix-template.csv"
      echo "manifest: $evidence_root/manifest.txt"
      echo "plan: $evidence_root/plan.txt"
      echo "track-manifests:"
      echo "  - $evidence_root/q2-linux/track-manifest.txt"
      echo "  - $evidence_root/q2-windows/track-manifest.txt"
      echo "  - $evidence_root/q2-sb/track-manifest.txt"
      echo
      validate_run_root "$evidence_root"
      ;;
    validate)
      if [[ -n "${positional[2]-}" ]]; then
        evidence_root="${positional[2]}"
      elif [[ -n "$explicit_root" ]]; then
        evidence_root="$explicit_root"
      else
        echo "validate requires a run_root path"
        exit 2
      fi

      validate_run_root "$evidence_root"
      ;;
    help|"")
      usage
      ;;
    *)
      usage
      echo
      echo "unknown command: $command"
      exit 2
      ;;
  esac
}

main "$@"
