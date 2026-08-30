# Pass 08 qualification-campaign and publication-admission design — 2026-08-30

**Design status:** reviewed implementation boundary; no schema or live
publication mutation preceded this record.

**Selected source HEAD:**
`30c8eb7421c3d47d499bd18b1b2044b285e9a59e`

**Installed baseline (separate authority):** Build 97, receipt
`dev.pxestudio.local-helper.component` version `97`, package SHA-256
`c5639bffbc3852285bfbeb268286732db4e02d218785b5c1ca974a1cb4ae33c5`.

**Historical live authority (unchanged):** Build 95 Q2 attended and unattended
at the exact roots named in
`../PXEASE_R0_Q1_Q2_COMPLETION_2026-08-29.md`.

## 1. Read-only finding

The current helper store is schema 1 and durably accepts/revokes exact
`QualificationEvidenceRecord` values. Its exact comparison is sound for one
capture generation, but the normal publication boundary is not complete:

1. `QualificationPublicationContext` contains one global `installMode`, driver
   set, unattended bundle, and custom-recipe identity for every image/profile.
2. `BootScriptPublisher` decides admission at image level before iterating
   profiles. One admitted Manual tuple can therefore expose another profile for
   that image, including an Automated route with a different answer bundle.
3. The publisher reuses a capture generation only when all records name one
   generation. Independent Ubuntu and Windows captures name different immutable
   generations, so a new random generation cannot match either record.
4. Normal production composition supplies no qualification publication
   context. Capture publication is deliberately exempted, but capture does not
   accept evidence and is not a durable menu.
5. Revocation refreshes the publisher's in-memory record list but does not
   replace an already-active immutable generation.

Dropping the generation comparison, inventing a common UUID, or retaining the
global mode would weaken the accepted evidence contract. The replacement must
make generation transition explicit and move admission to each profile route.

## 2. Bounded authority model

### 2.1 Immutable route identity

Every Manual or Automated profile/firmware route has one canonical
`QualificationRouteIdentity`. It binds:

- image family, SHA-256, byte count, and architecture;
- provider ID and provider-manifest SHA-256 when present;
- recipe ID, exact recipe-pack manifest SHA-256, and custom-recipe SHA-256 when
  present;
- profile UUID, revision, canonical profile SHA-256, and install mode;
- exact unattended/answer-bundle SHA-256 for Automated routes and absence for
  Manual routes;
- firmware and Secure Boot state;
- driver-set SHA-256;
- source commit, whole-package SHA-256, app build/hash, helper build/hash, and
  toolchain SHA-256;
- machine/client identity and topology SHA-256.

The canonical profile digest includes the complete persisted profile value,
including ordering and timestamps. This is intentionally stricter than hashing
only the currently rendered fields: any profile mutation forces route
re-evaluation. It therefore includes the profile ID, image ID,
enabled/default/ordering semantics, allowed firmware, kernel arguments,
Windows source mode, install mode, automated adapter/pack/bundle reference,
unattended payload digest, customization values, and persisted timestamps. Two
profiles with the same image and mode are still distinct routes.

### 2.2 Capture identity

Capture provenance remains immutable and is never rewritten as publication
provenance. Each schema-2 evidence record additionally binds:

- a real campaign UUID allocated before capture;
- the exact capture-generation UUID;
- the exact capture-generation manifest SHA-256;
- its evidence manifest and retained artifact hashes.

Required gates may have been observed in different capture generations. Those
generation IDs remain in their records and in the later admission proof.

### 2.3 Helper-owned campaign

A `QualificationCampaignRecord` is a bounded helper-owned decision over an
explicit set of already accepted evidence-record IDs. It has an accepted,
expired, or revoked lifecycle and carries authority, creation, expiry, and
revocation metadata.

For each route identity, the helper verifies the family-specific gate set:

- Ubuntu non-Secure-Boot: Q0 and Q1;
- Windows non-Secure-Boot: Q0 and Q2;
- a Secure Boot route: Q0 plus Q2-Secure-Boot;
- other families: their separately declared required gate set; an empty or
  unknown set never admits publication.

Every record in a route group must match the complete route identity. Only its
gate, evidence, and capture-generation provenance may differ. A campaign may
contain several families and profiles, but one route cannot borrow a gate from
another image, profile, mode, firmware, package, topology, recipe, answer, or
driver tuple.

Accepting a capture record does not accept a campaign. Accepting a campaign is
an explicit management-owner operation validated and persisted by the helper.
The app can submit a reviewed request and display the result; it cannot write
the store or synthesize authority locally.

### 2.4 Publication admission

Normal publication allocates a fresh, real publication-generation UUID. For
each enabled profile and firmware branch, the publisher computes the canonical
route identity from the immutable catalog/profile, active verified recipe pack,
and measured candidate/runtime context. The helper authority returns either:

- no admission, so only that route is omitted; or
- a `QualificationPublicationAdmission` containing campaign ID, publication
  generation ID, route digest, required gate-to-record mapping, capture
  generation IDs, and the earliest campaign/record expiry.

The admission is written into the sealed boot-generation manifest beside the
exact profile route. Generation validation requires one valid admission per
non-capture menu entry and rejects orphan, duplicate, mismatched, expired, or
unreferenced admissions. The new publication UUID never replaces a capture
UUID; the manifest records the reviewed transition between them.

Capture generations remain separately tagged and cannot carry normal
admissions. A capture menu remains exactly scoped and never becomes the active
durable menu merely because its guest outcome succeeded.

## 3. Schema-2 migration

The helper qualification store advances atomically from state schema 1 to 2:

- preserve every schema-1 record byte-for-value after decoding;
- add an empty campaign collection;
- mark legacy records as exact-generation-only authority;
- create no campaign, profile binding, package binding, or acceptance by
  inference;
- write the migrated state atomically with private helper ownership/mode;
- on decode, validation, permission, or replacement failure, leave the old
  store intact and fail closed.

Legacy schema-1 records can still explain historical evidence and can admit
only their original exact generation under the old equality rule. They cannot
unlock a new normal generation. A schema-2 campaign requires schema-2 records
with every new route/candidate field present.

The boot-generation manifest advances independently. Older retained schema-2/3
generations remain readable for rollback integrity, but a normal publication
created by the new publisher requires the new manifest schema and route
admissions. A legacy generation cannot be promoted as current campaign proof.

## 4. Mutation and failure order

1. Capture into a fresh immutable evidence root.
2. Validate artifact bounds/hashes and record identity; do not accept
   automatically.
3. Explicit helper-authorized record acceptance.
4. Explicit helper-authorized campaign acceptance over named record IDs.
5. Build a fresh normal generation route by route.
6. Validate route/admission/asset/script closure and seal the generation.
7. Atomically activate the generation; retain one validated Previous
   generation under the existing rollback contract.

Revocation and expiry must not leave an admitted old route being served. This
Pass 08 implementation accepts qualification-authority mutations only while
the service is Offline. The helper persists the decision and the next normal
publication omits only affected routes. An Online mutation is rejected before
the store changes; the runtime does not attempt an implicit pause/resume cycle
and cannot continue serving a stale admitted generation after a successful
mutation. Recipe activation/rollback and profile/image mutation use the same
route-level re-evaluation before a later start.

## 5. Least-authority presentation/API boundary

- Read/list operations expose redacted campaign/record identity, status,
  dimensions, expiry, and revocation state, never credentials or unrestricted
  evidence paths.
- Capture completion creates a reviewable candidate only.
- Accept record, accept campaign, revoke record, and revoke campaign are
  distinct management-owner commands with bounded reasons and idempotency.
- UI labels distinguish Captured, Record accepted, Campaign accepted,
  Published, Expired, and Revoked.
- Gemma output may prefill a non-authoritative family/recipe draft. No Gemma
  value enters an accept request, route digest, campaign decision, Ready state,
  recipe activation, or publication admission unless independently established
  by deterministic host evidence and explicit authority.

## 6. Adversarial fail-closed matrix

| Case | Required result |
| --- | --- |
| Record captured but not helper-accepted | No campaign admission; no normal menu route |
| Accepted records but campaign absent/unaccepted | No normal menu route |
| Legacy schema-1 record used for a new generation | Denied; no inferred campaign |
| Fabricated shared generation UUID | Denied by capture manifest hash/record identity |
| Publication UUID differs from capture UUID without sealed admission | Generation validation fails |
| Ubuntu and Windows records from different capture generations in one reviewed campaign | Both exact routes may coexist; both capture IDs remain in manifest |
| Gate borrowed across campaigns | Denied |
| Gate borrowed across image family/hash/size | Denied |
| Same image, wrong profile UUID/revision/digest | Only the matching profile remains |
| Manual record used for Automated profile | Automated route omitted |
| Automated record used for Manual profile | Manual route omitted |
| Wrong or absent unattended/answer-bundle digest | Automated route omitted |
| Different recipe ID or signed manifest digest | Affected route omitted |
| Recipe rollback to the exactly qualified manifest | Route re-evaluated; admitted only on exact match |
| Wrong provider/provider-manifest/custom-recipe digest | Affected route omitted |
| Wrong firmware or Secure Boot state | Affected firmware branch omitted; ordinary UEFI does not imply Secure Boot |
| Wrong driver-set digest | Affected route omitted |
| Wrong source/package/app/helper/toolchain identity | Affected route omitted |
| Wrong machine/client or topology digest | Affected route omitted |
| Expired record or campaign | Affected route omitted before external admission resumes |
| Revoked record | Only routes requiring that record are removed |
| Revoked campaign | Only that campaign's routes are removed |
| Corrupt/duplicate/oversized store or campaign | Store load fails closed; no admitted menu |
| Missing/tampered admission in boot manifest | Generation validation fails |
| Admission references a route absent from menu or vice versa | Generation validation fails |
| Active recipe/profile/image changes after admission computation | Final validation/republication omits or rejects the route |
| Capture profile/menu used as normal publication | Denied by capture/normal manifest kind |
| Hostile Gemma verdict requests Ready/accept/activate/publish | Ignored or rejected; deterministic review remains required |

## 7. Pass boundary and non-goals

This design does not alter the protected Windows SMB/VirtDisk transaction,
make a historical package current, claim physical hardware, infer Secure Boot
from unsigned UEFI/QEMU, or auto-import retained evidence. Live publication is
permitted only after schema-2 implementation and the focused adversarial suite
pass, with a fresh evidence root and an exact exposure/cleanup operation.
