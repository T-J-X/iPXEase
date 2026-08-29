<!-- cspell:words HMAC -->

# Organisations and roles

This feature owns the IPXEase organisation account subtree. It resolves the
actor and active organisation on the server, asks W07 for live authorisation on
every query or command, and keeps all tenant identifiers bound to that active
membership. Client-side capability flags only shape the interface; they are
never authority.

## Default role policy

| Capability                                     |           Owner |         Admin | Billing |                  Member |
| ---------------------------------------------- | --------------: | ------------: | ------: | ----------------------: |
| View organisation                              |             yes |           yes |     yes |                     yes |
| Update organisation                            |             yes |           yes |      no |                      no |
| Invite, resend, revoke                         |             yes |           yes |      no |                      no |
| Remove non-owner members                       |             yes |           yes |      no |                      no |
| Change non-owner roles to admin/billing/member |             yes |           yes |      no |                      no |
| View private member fields and invitations     |             yes |           yes |      no |                      no |
| View/manage billing                            |             yes | no by default |     yes |                      no |
| View organisation licence                      |             yes |           yes |      no | assigned resources only |
| Manage devices                                 |             yes |           yes |      no |    own assignments only |
| Transfer ownership or review deletion          | yes + fresh MFA |            no |      no |                      no |

W07 may grant an optional admin billing policy or assignment-scoped member
resources, but it must do so from current server data. Billing never receives
organisation licence reveal by virtue of its role.

## Producer seams

- W13 final tip `09f26dd6498e70f338f7b5595125002ede55fb8b` exports
  `getOrganisationActorContext` and
  `betterAuthOrganisationGateway` from
  `@/features/auth/public/organisations`. Browser access to Better Auth's
  organisation endpoints is deny-all; the gateway is server-only. Its
  `transaction-authority` module freshly resolves W05 principals, purpose-bound
  fresh-auth proofs, and trusted per-request network evidence without browser
  input.
- W05 final producer `1fbb779795cb711f2ca323749014e1d4777abd94`
  supplies the canonical opaque aggregate/consequence revisions, member
  licensing-consequence contracts, minimal rate-limit actor context, and
  locked transaction gateway. Role changes, member removal consequences,
  ownership transfer, audit, and derived email intents commit in one short
  transaction.
- W00's reserved `@/server/composition/organisations` root supplies the one
  memoized `OrganisationInfrastructure` instance. W15 never reads database or
  HMAC environment values and never creates another client.
- W07 exports principal construction and permission/object/target
  authorisation from `@/lib/security/authorize`, MFA enrolment and step-up
  evaluation from `@/lib/security/fresh-auth`, closed audit events from
  `@/lib/security/audit`, atomic limiting from `@/lib/security/rate-limit`, and
  indistinguishable public failures from `@/lib/security/safe-problem`.
- W20 final producer `a4d8f7f9f3b8cdb972236d2b55f35eaf6ce57944`
  exports `createRequestId` from the documented observability path.
- W16 producer `064851804c262c9f2bb04d8b3e25baafaa39ffaa` owns billing
  vendor adapters. W15 consumes one server-only, organisation-bound summary
  and history projection plus invoice/portal handoffs and interruption
  contracts. Projection reads use `billing:read`; invoice handoff adds W16's
  fresh-authentication check; portal creation uses `billing:manage` plus
  `billing.change_subscription` step-up.
- W17 producer `9363540dddfff9d97f6910aa7bf0de6b62f40760` owns licensing
  vendor adapters. W15 consumes W05's exact
  `OrganisationMemberLicensingImpact` preview and W17's no-argument,
  organisation-bound authorised link resolver. Billing and licensing results
  are discarded and audited if their server-resolved organisation differs
  from W13's fresh snapshot. Browser-safe models never contain Paddle/Keygen
  identifiers.
- W19 final producer `58388c99384c4dcfa0372d5703d460c341f68421`
  exhaustively maps the six canonical W05 organisation email intents.
  W13 supplies invitation transaction policy; W05 derives role-change,
  removal, and two ownership-transfer intents from locked rows. W15 constructs
  no recipient or presentation payload.
- W14 producer `2a29d1ea6f545ab00a16b970f262823d6ad258dc` owns the
  account shell and presentation primitives consumed during integrated Phase
  B. No W14 fixture or presentation DTO is authority.

The ordinary path-mapped modules under `__fixtures__` are compile-only Phase A
doubles for missing producers. They are not imported by production code and
cannot augment or narrow integrated producer modules in the root TypeScript
project.

## Better Auth 1.7.2 boundary

`BETTER_AUTH_ORGANISATION_POLICY` is the W13 configuration input: verified
recipient email, 48-hour invitations, owner creator role, static billing role,
teams/dynamic roles off, no additional fields, and deletion off. Built-in
member mutation permissions are intentionally empty because W05 owns the
locked last-owner, assignment, audit, and notification transaction.

Invitation acceptance returns the same response for unknown, expired,
replayed, or email-mismatched references. Resends retain the opaque reference
and replace its expiry. Acceptance links target the frozen static W19 action
path `/account/organisation/invitations/accept?token=…`, which is dynamic,
`noindex`, `no-store`, and `no-referrer`. W15 treats the token only as an
untrusted, purpose-bound action reference; W13 consumes it atomically before
the persisted invitation ID is resolved.

Invitation delivery/acceptance/revocation use W05's canonical email intents and
commit their audit row and outbox enqueue with the identity mutation. Acceptance
must additionally lock the live member-limit boundary; Better Auth's replay
compare-and-set does not by itself serialise concurrent plan-limit checks.

Member role change, member removal, and ownership transfer transactions derive
the exact canonical W05 kinds
`organisation_member_role_changed`, `organisation_member_removed`, and
`organisation_ownership_transferred` without accepting recipient or
presentation data from W15. Ownership transfer resolves two intents from
committed rows: one for the previous owner and one for the new owner.

The browser receives only decimal opaque revision tokens. W15 validates their
wire form, while W05 locks the organisation row and compares both revisions
before every role, removal, or ownership mutation.

## Fail-closed decision

W05's canonical ownership transaction demotes the previous owner to `admin`
and preserves exactly one owner. Organisation deletion remains disabled until
billing, licence, device,
retention, recovery, and customer-notification consequences are approved.
An authorised fresh-MFA attempt records a blocked audit event and performs no
deletion.

## Verification

Twenty-eight synthetic tests cover all four roles, two unrelated
organisations, active-org switching, object substitution, invitation
expiry/replay/email binding, last-owner protection, concurrent role/ownership
races, billing/licence boundaries and handoffs, transactional removal
consequences, denied audit events, rate limits, and cross-request query
isolation.

The final source was overlaid on corrected C1
`1667ab5e0487c37d177c448f242a78618298e310` with the frozen W13, W14,
W16, W17, W19, and W20 producer seams above. Static checks, the focused 28-test
suite, the production build, and shared browser accessibility checks pass.
Focused browser checks cover all three organisation routes at 320 pixels and
desktop widths in light and dark modes, a 200% text-resize reflow check,
keyboard traversal through W15 controls, axe WCAG A/AA checks, no horizontal
overflow, `noindex`, and private `no-store` responses.

Live PostgreSQL transaction/isolation evidence, authenticated multi-tenant RSC
evidence, and VoiceOver remain integration/manual gates while W13's configured
organisation gateway is deliberately unavailable. Corrected C1's root skip
link also targets `#main-content`, while W14's account shell names its main
landmark `#account-main`; that shared-shell mismatch is an external integration
request and is not worked around in W15.
