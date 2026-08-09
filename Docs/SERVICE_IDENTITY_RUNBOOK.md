# PXE Studio service identity runbook

PXE Studio's production data plane uses one dedicated local account and group,
both named `_pxestudio`. The helper fails closed if either identity is absent,
uses UID/GID 0, has a mismatched primary group, or resolves any supplementary
group. It never falls back to `nobody`.

The source-enforced contract is `ServiceIdentityInstallContract`:

- hidden local user and group: `_pxestudio`
- home: `/var/empty`
- shell: `/usr/bin/false`
- password authentication: disabled
- primary group: `_pxestudio`
- supplementary groups: none

## Evidence boundary

Creating or repairing a macOS local account requires a privileged installer on
the target Mac. Repository tests validate the contract, filesystem policy,
rendered child configuration, privilege-drop arguments, and private log sink.
They do **not** prove that an installed package created the Directory Services
records. A signed installer/upgrade run must capture the verification commands
below as external release evidence.

The production launch daemon must also be attested as UID 0. Runtime startup
fails before filesystem mutation when the control plane is not root. The
installer remains responsible for proving UID/GID uniqueness, password-disabled
and hidden Directory Services attributes, and root-owned non-writable bundled
resources; POSIX account lookup alone cannot prove those properties.

## Clean install

Run these steps only from the signed, root-owned installer. First enumerate
existing IDs with `dscl . -list /Users UniqueID` and `dscl . -list /Groups
PrimaryGroupID`, then allocate unused system-range numeric IDs according to the
deployment policy. Never reuse an ID that already exists.

Create the `_pxestudio` group, then create `_pxestudio` with that group as its
primary group, `/var/empty` as its home, `/usr/bin/false` as its shell,
`IsHidden=1`, and no password authentication authority. Do not add it to any
other group. The installer must treat a partially existing or name/ID-colliding
record as a repair error, not overwrite it.

After account creation, launch the privileged helper's repair operation. Its
filesystem policy must produce:

| Path | Owner/group | Mode | Capability |
| --- | --- | --- | --- |
| application root, `Library` | `root:_pxestudio` | `0710` | known-path traversal only |
| `Library/Images`, `Library/Assets` | `root:wheel` | `0700` | daemon only |
| `Library/Boot`, `Library/Boot/Generations` | `root:_pxestudio` | `0710` | known `Active` pointer traversal only |
| Active generation directories/files | `root:_pxestudio` | `0550` / `0440` | HTTP read-only |
| Previous/inactive generation root | `root:_pxestudio` | `0500` | daemon only; contents retained for rollback |
| `TFTP` root | `root:_pxestudio` | `0550` | read/execute for dnsmasq; never writable |
| exact allowlisted TFTP bootstrap files | `root:_pxestudio` | `0440` | dnsmasq read-only |
| `State`, `Logs` | `root:wheel` | `0700` | daemon only |
| `Logs/dnsmasq.log` | `root:wheel` | `0600` | bounded redacted sink |

## Upgrade and repair

Stop supervised children before changing ownership. Re-resolve both records and
verify their names, non-root IDs, primary-group match, and group list. Repair
only paths owned by root or the already-validated `_pxestudio` identity; reject
symlinks, hard-linked files, unexpected file types, or group/world-writable
ancestors. Reject extended ACLs. Do not recursively `chown` a user-selected
library source.

Legacy world-readable managed media must be made daemon-private. Republish a
fresh immutable Active generation so only its copied payloads become readable
by `_pxestudio`; never grant `_pxestudio` access to live `Images` or `Assets`.
The publication repair path migrates trusted legacy generation modes
`0555/0444` to `0550/0440`, exposes only Active, and gates Previous at `0500`.
Any unsafe owner, link, type, or ACL fails closed.

TFTP contains exactly the seven manifest-verified bootstrap basenames. Unknown,
nested, symbolic-link, hard-link, or unrecognized temporary entries block
startup. dnsmasq intentionally does not use `tftp-secure`: that option requires
the unprivileged runtime UID to own each file, which would let a compromised
child chmod and rewrite it. Root ownership plus `0440` files and a root-owned
non-writable `0550` directory is the integrity boundary. dnsmasq needs the
service group’s read+execute directory capability to open the allowlisted
bootstrap files after dropping privileges; it never receives write access.

Only new opens are revoked when Active changes. A file descriptor already
pinned for an in-flight transfer remains readable by design; absolute immediate
revocation would require restarting the HTTP worker or a root descriptor broker.

The dnsmasq log pipe uses one EOF-driven reader, a bounded 32-chunk stream, and
one writer. Process exit and crash restart both await EOF before the stream is
finalized. It frames complete lines before redaction, drops partial lines after
buffer loss, bounds the on-disk owner-only sink, and rewrites legacy sink
contents through the same redactor during repair.

## Required external verification

Capture the output and package version for:

```text
dscl . -read /Users/_pxestudio RecordName UniqueID PrimaryGroupID NFSHomeDirectory UserShell IsHidden
dscl . -read /Groups/_pxestudio RecordName PrimaryGroupID GroupMembership
id -G _pxestudio
stat -f '%Su:%Sg %Mp%Lp %N' '/Library/Application Support/PXE Studio' \
  '/Library/Application Support/PXE Studio/State' \
  '/Library/Application Support/PXE Studio/Logs' \
  '/Library/Application Support/PXE Studio/Library/Images' \
  '/Library/Application Support/PXE Studio/Library/Assets' \
  '/Library/Application Support/PXE Studio/TFTP'
```

`id -G _pxestudio` must contain exactly the dedicated primary GID. Also inspect
the running HTTP and dnsmasq processes with a root-owned diagnostic and prove
their effective UID/GID are `_pxestudio` and their supplementary group list is
empty.

Prove that no other user has the selected UID or primary GID and that the
`_pxestudio` group has no member other than an optional explicit `_pxestudio`
self-entry. Capture a live TFTP RRQ smoke test for every allowlisted bootstrap
and negative RRQs for traversal, absolute paths, symlinks, hard links, and
unknown files. Capture the bundled-resource owner/mode and digest immediately
before launch to close the repository-to-runtime evidence boundary.

## Emergency stop and uninstall

Emergency stop terminates only PID-identity-verified supervised children before
changing files or Directory Services. Uninstall preserves user-referenced
sources, removes PXE Studio-owned state only after explicit product policy
approval, and deletes the `_pxestudio` user/group last. If any owned process is
still alive or any ownership/type check fails, uninstall stops and reports the
remaining external repair action.
