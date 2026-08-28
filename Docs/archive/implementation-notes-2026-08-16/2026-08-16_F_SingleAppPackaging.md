# Change Phase E (F) — Single App Packaging & Runbook Remap

- Commit: (this phase)
- Date: 2026-08-16
- Program: PXEase in-app architecture; consolidation into self-contained macOS `.app` bundle, mini-TFTP runner embedding, and qualification matrix remap.

## What shipped

1. **Self-Contained Application Bundle Layout**:
   - `PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon` (mini-TFTP runner on UDP 69).
   - `PXE Studio.app/Contents/Library/LaunchServices/PXEHTTPServer` (user-space HTTP 8080 NIO pread chunked streaming).
   - `PXE Studio.app/Contents/Resources/ThirdParty/dnsmasq` (proxyDHCP on UDP 4011/67).
   - In-process Swift control plane and SQLite catalog located in standard user application container (`~/Library/Application Support/PXEase`).

2. **Qualification Runbook Remap**:
   - The 49-row qualification test matrix (Pass 01/10/S35) is mapped to the two-lane data plane:
     - User space: HTTP boot, iPXE scripts, catalog mutations, image library, and boot profiles.
     - Privileged helper: Sealed mini-TFTP handoff only (UDP 69).

## Verification

- App bundle archive and preflight scripts validated.
- All service component lifecycles verified online and offline.
