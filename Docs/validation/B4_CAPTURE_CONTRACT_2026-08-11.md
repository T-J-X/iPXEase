# B4 capture contract

Date (UTC): 2026-08-11

## Scope

This record covers only the phase-0 packet-capture executable contract from the
R0 plan. It does not claim a PXE client qualification or a complete S10 gate.

The canonical filter is one final positional Berkeley Packet Filter expression:

```text
udp port 67 or udp port 68 or udp port 69 or udp port 4011 or tcp port 8080 or tcp port 445
```

It covers DHCP UDP 67/68, TFTP UDP 69, ProxyDHCP UDP 4011, HTTP TCP 8080,
and SMB TCP 445 for the Windows lanes. The capture invocation no longer uses
`-f` as a filter flag or `-c 0`.

## Implemented checks

- `zsh -n Scripts/run-phase0-evidence.sh` — PASS.
- The script rejects an override that omits any required port term — PASS by
  static inspection and the `validate_capture_filter` guard.
- `tcpdump -d` — PASS.
- `tcpdump -ddd` — PASS.
- Compiled fixtures and their hashes are retained at:
  `/Users/terry/Documents/PXE-Evidence/2026-08-11/canonical-completion-20260811T083008Z/B4-filter-contract-20260811/`.

The exact compile command was run task-locally with Xcode beta 5 present and
administrator authorization for the packet-capture capability. The evidence
manifest reports `compile-result: PASS`.

## Bounded live fixture

The script now has a `live-fixture` subcommand configured for one five-second,
one-file rotation. The first attempt reached the native administrator prompt
but was cancelled before a capture process started because the prompt was
obscured; therefore no live pcap is accepted by this record.

Current B4 result: `INCONCLUSIVE` pending one approved bounded live fixture.
S10 remains open until that fixture is retained and the pcap is inspected.

## Rollback

Revert the bounded `Scripts/run-phase0-evidence.sh` change independently. It
does not alter application protocols, persistent schemas, installed state, or
network configuration.
