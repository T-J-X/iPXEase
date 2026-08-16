# Change Phase D1 — Mini-TFTP runner core (sealed read-only payload)

- Commit: (this phase — see git log)
- Date: 2026-08-16
- Program: PXEase in-app architecture; handover section 4.D (Phase C of the design)
- Preceded by: `e8ad35d` (Start-gate hotfix)

## What shipped

The first-party **mini-TFTP runner core**: a bounded, read-only TFTP server
(RRQ-only) that serves exactly the **sealed payload manifest** — nothing
outside the manifest is servable, and the whole payload is hash-verified
before the server can start. This is the engine the privileged runner will
bind to UDP 69 in D2 (`installPayload` on the runner surface); the core
itself is protocol logic and is fully tested on unprivileged loopback ports.

## Files

- `Sources/PXECore/MiniTFTPPayloadManifest.swift` —
  `MiniTFTPPayloadManifest` (schema v1, per-entry relative path + SHA-256 +
  byte count; traversal/absolute/control-char paths and malformed digests are
  rejected) + `MiniTFTPPayloadVerifier` (hash-bound directory verification,
  fail-closed on missing/mismatched files).
- `Sources/PXEServiceKit/MiniTFTP.swift` —
  - `MiniTFTPServer` actor: primary UDP bind + RRQ dispatch loop (bounded
    receive polling so `stop()` is always observed), per-request ephemeral
    TID transfer socket, DATA blocks with RFC 2347 OACK/blksize negotiation
    (512–8192), bounded retransmission on missing ACKs, ERROR opcodes for
    refusals (file-not-found for unsealed paths, illegal-operation for WRQ
    and malformed packets).
  - `MiniTFTPRequestPacket` (strict RRQ/WRQ parser), `MiniTFTPRequestOptions`
    (blksize/tsize/timeout, first-seen order), `MiniTFTPPeerAddress`
    (Sendable peer wrapper).
  - ACK validation: same-host (IP) + opcode + block number; the transfer
    keeps the original peer TID for DATA (the client may answer from a new
    TID, RFC 1350).
- `Tests/PXEServiceKitTests/MiniTFTPTests.swift` — 8 tests: manifest
  validation, hash-bound verification fail-closed paths, exact-bytes RRQ
  transfer with TID handshake, blksize/OACK negotiation, unsealed-path and
  WRQ refusals, silent-client retransmission timeout, start/stop on an
  ephemeral port, tampered-payload start refusal.

## Engineering notes

- The dispatch loop must never block: the listen socket polls with
  `SO_RCVTIMEO` and the loop runs in a detached task; a bare blocking
  `recvfrom` inside the actor wedges `stop()`.
- `sockaddr_in` is not Sendable: the public seam takes `MiniTFTPPeerAddress`.
- The serve boundary is the MANIFEST, not the directory listing: extra files
  in the payload root are never resolvable.

## Next (D2)

- `installPayload` (and a clear/status pair) on the runner surface
  (`DataPlaneRunner` + the shrunken daemon): the app stages the payload and
  manifests it; the privileged runner verifies and binds UDP 69; lifecycle
  tie-in with start/stop; the user-lane dnsmasq keeps serving proxyDHCP/HTTP
  only.
