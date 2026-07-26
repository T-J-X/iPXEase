# Download provider specification

## Scope and provider priority

Providers supply lawful media metadata and publisher-controlled URLs. Priority is official Microsoft, official distribution/project, official mirror, user-configured provider, then opt-in community metadata with explicit provenance. A community provider may point to official media; it cannot bundle modified media, activation bypasses, piracy tools, hidden scripts, or executable installers.

Interactive publisher pages, authentication, license acceptance, expiring sessions, or anti-automation controls are represented as `requiresUserInteraction`. PXE Studio does not scrape, bypass, or claim an automated provider in those cases.

## Contracts

`DownloadProvider` declares stable ID/version, display name, provenance/publisher, trust tier, capabilities, supported products/versions/editions/architectures/variants, mirror policy, interaction requirement, checksum/signature metadata support, range/resume support, and compatible recipe hints.

The provider interface is data-oriented:

1. list bounded product metadata;
2. resolve a selected artifact and lawful source/mirror candidates;
3. return expected length, validators, digest/signature information, expiry, and interaction requirements;
4. never return executable code.

## Persistent job state machine

```text
queued -> preflighting -> downloading <-> paused
                         |             |
                         v             v
                      verifying -> completed -> discovering/importing
                         |
                         v
                       failed
```

Cancellation is terminal unless the user explicitly keeps a reusable partial. Retry creates a history event and preserves only validators that remain valid. Sleep/restart moves active work to interrupted/paused and requires source revalidation.

Persist: job/provider/artifact IDs, destination mode, managed partial path, received/expected bytes, SHA-256 state or restart requirement, ETag, Last-Modified, final/original URL with secrets stripped, mirror provenance, retry count, timestamps, recipe compatibility snapshot, verification results, and bounded redacted history.

## Storage and transport invariants

- Preflight reserves final bytes, temporary overhead, extraction estimate where known, and configured free-space reserve.
- Concurrency and per-host work are bounded; downloads stream with bounded memory.
- Resume is used only after matching strong validators and a valid byte range. A changed/absent validator restarts safely.
- Redirect count/schemes/hosts follow provider policy. Credentials and query secrets are never logged.
- Completion requires exact length when supplied, SHA-256, and publisher signature verification where available.
- Unverified or signature-failed bytes never enter the image catalog as Ready.
- Duplicate verified SHA-256 attaches provenance/location without copying unnecessarily.
- Automatic discovery/import begins only after verification and remains subject to recipe readiness.

## Destination modes

- managed library copy;
- a user-selected bookmarked folder, written by the sandboxed app/broker under its grant;
- download-only handoff requiring later explicit discovery.

The daemon never treats an arbitrary destination path string as authority. Managed cleanup targets exact job-owned paths. User-owned completed files are never implicitly deleted.

## Deterministic tests

A fake provider and fake byte transport cover metadata selection, mirror fallback, bounded concurrency, pause/cancel/retry, valid and invalid range resume, ETag/Last-Modified change, checksum mismatch, signature failure, truncated/oversized responses, restart recovery, redacted logs, storage rejection, duplicate completion, and post-verification discovery. Network tests, if any, bind only an ephemeral loopback port and are separately documented; no test contacts a live publisher.

