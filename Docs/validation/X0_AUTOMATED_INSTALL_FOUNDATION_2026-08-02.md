# X0 automated-install foundation — 2026-08-02

## Result

The automated-install track has a durable, fail-closed foundation. It is not a
completed automated installer and does not close the X0 unattended-install
gate.

PXE Studio now distinguishes `Manual` and `Automated` boot-profile intent.
Manual remains the default for new profiles and for every legacy profile that
predates this model. The native profile editor presents both modes, explains
their consequences, and keeps Automated unavailable unless an OS-specific
publication adapter is genuinely supported. There is no silent fallback from
Automated to Manual.

## Durable contract

An automated draft must reference all of the following without embedding its
configuration bytes:

- one typed OS-specific adapter;
- one exact signed recipe-pack identifier and semantic version;
- the exact canonical recipe-pack manifest SHA-256;
- one support-asset relative path, exact byte count, and SHA-256 from that pack.

Catalog schema 9 introduced storage for only that immutable reference; schema
10 retains it unchanged. Migration defaults all existing profiles to Manual,
retains a pre-migration backup, and rolls back without partially adding the new
columns when migration fails.

Persistence rejects a missing bundle, malformed paths/digests, the wrong OS
family, an inactive or different recipe-pack version, a changed manifest, or a
support asset whose path, size, or digest is not present in the active signed
pack. Automated drafts must stay disabled. Both catalog mutation and boot
publication independently reject enabled Automated profiles before any active
generation changes.

## Security boundary

Boot profiles, service snapshots, SQLite rows, audit messages, and generated
iPXE scripts contain no configuration payload or plaintext secret. The
reference is not itself an authorization to publish its bytes. A future adapter
still requires a separate threat model for client scoping, secret handling,
transport exposure, cancellation, rollback, cleanup, and recovery.

The declared adapter identities are Ubuntu autoinstall, Debian Preseed, Fedora
Kickstart, Ignition, and Windows unattend. Every publication-availability flag
is currently false. This is intentional: none has yet completed secure
delivery plus VM and physical qualification, so the application does not
advertise automation that it cannot perform safely.

## Verification

The new automated-install coverage verifies:

- Manual defaults and legacy decoding;
- paired mode/reference invariants;
- OS-specific adapter metadata and honest availability;
- reference-only DTOs with no configuration payload;
- schema-9 migration, backup, rollback, persistence, and reopen;
- exact active recipe-pack and support-asset binding;
- rejection of wrong-family and changed-digest drafts;
- rejection of enabled Automated profiles at mutation and publication;
- preservation of the previous active boot generation on rejection.

With the verified-download-source and UI integration in the same working tree,
the complete Swift package gate passed 422 tests: 18 integration, 94 app, 258
service, and 52 core tests. `git diff --check` also passed.

## Remaining gate

Before any Automated option can become available, at least one adapter must add
secure client-scoped configuration delivery, bounded cancellation and recovery,
positive and negative automated tests, retained VM evidence, and the required
physical proof. Until then, PXE clients continue to receive only the validated
interactive Linux or Windows path.
