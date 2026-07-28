content = """# Phase 3 — Durable jobs, audit, sessions, and event stream (Part 2)

The `OperationJournal` has been successfully refactored to use SQLite, dropping the legacy JSON file. The remaining work for Phase 3 involves implementing the unified Event Bus, `dnsmasq` parsing, HTTP instrumentation, and session tracking.

## User Review Required

- **Event Bus Strategy:** We will introduce a new `EventBus` actor in `PXEServiceKit` to handle event subscription, cursor replay, and retention, backed by the `audit_events` and `session_events` tables in SQLite.
- **DNSMasq Parsing:** We will build a production `DNSMasqEventParser` to ingest lines from the `BoundedDNSMasqOutputIngress` and emit structured `ClientSessionEvent` models, replacing synthetic fixtures.
- **HTTP Instrumentation:** The `HTTPAssetServer` will be instrumented to emit data transfer telemetry (GET, HEAD, stall events) to the `EventBus`, persisting them in `transfer_samples`.
- **Activity Replacement:** Existing app-local activity timers in `DaemonServiceRuntime` will be replaced with event-driven logic sourced from the `EventBus`.

## Open Questions

- Is there a specific retention limit (e.g., 30 days or X events) you'd like to enforce for the event tables in SQLite?

## Proposed Changes

### PXEServiceKit (Event Bus and Persistence)

#### [NEW] EventBus.swift
- Create an `EventBus` actor that provides:
  - `publish(event:)`
  - `subscribe(cursor:startingSequence:) -> AsyncStream<Event>`
  - Backing persistence into `CatalogStore.swift` (`audit_events` and `session_events`).

#### [MODIFY] CatalogStore.swift
- Add methods for `insertAuditEvent`, `insertSessionEvent`, `insertTransferSample`.
- Add cursor replay methods: `fetchEvents(since:)`.

### PXEServiceKit (DNSMasq Parsing)

#### [NEW] DNSMasqEventParser.swift
- Build a parser that extracts MAC addresses, IP addresses, TFTP file requests from dnsmasq log lines.
- Map matched lines to `ClientSessionEvent` and publish to the `EventBus`.

#### [MODIFY] DNSMasq.swift
- Instrument `BoundedDNSMasqOutputIngress` or `DNSMasqOutputFramer` to feed lines directly into `DNSMasqEventParser`.

### PXEServiceKit (HTTP Instrumentation)

#### [MODIFY] HTTPAssetServer.swift
- Instrument NIO channel handlers to record bytes transferred and stall durations.
- Emit transfer events and session telemetry to the `EventBus`.

### PXEServiceKit (Service Activity)

#### [MODIFY] DaemonServiceRuntime.swift
- Remove legacy `app-local` activity timers.
- Observe the `EventBus` to track active client sessions and trigger reconciliation when activity ceases.

## Verification Plan

### Automated Tests
- Run `swift test` with redacted DNSMasq log fixtures to verify `DNSMasqEventParser`.
- Run loopback HTTP transfer tests to confirm `transfer_samples` are inserted into SQLite.

### Manual Verification
- Deploy the modified daemon and boot a VM, observing that the database populates `client_sessions`, `session_events`, and `audit_events`.
"""

open("/Users/terry/.gemini/antigravity-ide/brain/5a2189ad-3819-4e08-b058-25ad0ca57b99/implementation_plan.md", "w").write(content)
