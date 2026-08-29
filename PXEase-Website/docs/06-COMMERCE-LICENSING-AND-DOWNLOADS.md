# Commerce, licensing, and downloads

## Recommended launch offers

PXEase is specialised infrastructure software that can save an operator hours of brittle setup and diagnosis. It should not be priced like a throwaway menu-bar utility. The recommended public catalogue is:

| Offer              |       Price recommendation | Rights                                                                                                                                         |
| ------------------ | -------------------------: | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| Trial              |    £0 for 14 days, no card | one verified person, one active Mac, starts at first successful activation                                                                     |
| Personal Perpetual |           **£99 one time** | personal/non-commercial use, one person, two active Macs, current major version, 12 months updates                                             |
| Pro                | **£15/month or £150/year** | commercial use, one person, five active Macs, continuous upgrades/support while subscribed                                                     |
| Business           |         **from £749/year** | five members, ten active Macs, organisation controls, transferable activations, invoice/PO path, priority support, offline licence-file option |

Consumer-facing UK prices must be displayed with applicable VAT included. Business price language identifies whether VAT is additional. Paddle PricePreview remains display authority for localisation/tax. The pricing data model must support future extra seat/activation packs without publishing them at launch.

This is the owner-approved recommendation, subject only to legal/catalogue validation and a final sanity check against a working release. It is not an open-ended price experiment.

### Pricing logic

- Personal at £99 treats PXEase as specialist infrastructure software while keeping a home-lab purchase below 7 months of Pro.
- Pro annual at £150 saves £30 against 12 monthly payments, an explicit 16.7% annual commitment discount.
- Business starts at £749 because 5 individual Pro annual seats total £750; the business tier exchanges that near-identical floor for organisation ownership, transfer, procurement, offline, and priority-support value.
- The 14-day trial starts on first successful activation so download or provisioning problems never consume evaluation time.
- Usage, conversion, support load, and buyer interviews may support a later owner-approved catalogue change, but implementation tasks never adjust prices autonomously.

## Systems of record

```mermaid
flowchart LR
    Checkout[Paddle Checkout] -->|signed webhook| Projection[(Entitlement projection)]
    Projection -->|idempotent provision| Keygen[Keygen licence]
    Keygen -->|licence / activation truth| Projection
    Projection --> Account[Customer account]
    Projection --> NativeAPI[Native API]
    NativeAPI --> App[PXEase macOS app]
```

- Paddle owns money, tax, transactions, subscriptions, adjustments, refunds, and chargebacks.
- Keygen owns licence policies, keys, activation limits, machines, revocation, and signed offline material.
- PostgreSQL stores a durable projection, joins identities/organisations to external IDs, and records idempotent processing/audit state.
- The native app verifies entitlements and cryptographic material; the website never invents a local “licensed=true” authority.

## Paddle catalogue

Create separate products/prices for:

- Personal Perpetual one-time;
- Pro monthly;
- Pro annual;
- Business annual base;
- approved seat/activation additions later.

Sandbox and live environments have entirely separate IDs, secrets, notification settings, client tokens, and domains. IDs live in validated environment configuration and a reviewed catalogue projection, never scattered through components.

## Checkout contract

1. User chooses an offer from active catalogue data.
2. Server verifies authentication/eligibility where required and creates a transaction or safe checkout configuration.
3. Browser opens Paddle Checkout with an official client-side token, allowed price ID, customer context, and opaque internal correlation ID.
4. Completion redirect says payment is being confirmed. It does not grant access.
5. Verified Paddle webhook is persisted uniquely and projects transaction/subscription state.
6. A fulfilment job issues or updates the Keygen licence idempotently.
7. Account displays `provisioning`, `active`, or a bounded recovery state.
8. Reconciliation compares Paddle, Keygen, and local projection until converged.

All price totals and proration previews come from Paddle. Browser-supplied amounts, customer IDs, plan rights, or organisation IDs are untrusted.

## Webhook reliability

- Read and preserve the raw body only as long as required for signature verification and bounded debugging.
- Verify Paddle signature and timestamp before trusting the event.
- Insert by unique vendor event ID; duplicates return success after confirming prior receipt.
- Acknowledge within five seconds after durable persistence.
- Use the vendor occurrence time/version to prevent older events overwriting newer state.
- Processing is a state machine with retry count, next attempt, last safe error code, and dead-letter/review state.
- `after()` may trigger a best-effort immediate drain, but a scheduled PostgreSQL outbox worker is the durability mechanism.
- Nightly reconciliation retrieves authoritative subscriptions/transactions and repairs projection drift.

## Entitlement model

An entitlement is derived, not manually toggled:

```text
payment/subscription state
  + product/price mapping
  + refund/chargeback/cancellation policy
  + organisation/user ownership
  + licence provisioning state
  = account-visible entitlement projection
```

Suggested states:

- `pending_payment`
- `paid_provisioning`
- `active`
- `past_due_grace`
- `cancel_scheduled`
- `expired`
- `refunded`
- `chargeback_hold`
- `revoked`
- `manual_review`

State transitions are explicit and tested; UI never infers them from an arbitrary combination of nullable timestamps.

## Cancellation, refunds, and plan changes

- Default subscription cancellation to period end and show the exact access end date.
- Preview changes and proration through Paddle before confirmation.
- Use Paddle customer portal for long-tail payment-method/invoice workflows initially, launched from an authorised server-created portal session.
- Refund and chargeback events update entitlement according to reviewed policy; high-risk cases can suspend new activations while preserving support/recovery access.
- A failed billing provider request is retryable and does not locally pretend success.
- Personal perpetual rights survive subscription cancellation because they are a separate product/policy, not an inferred fallback.

## Keygen licensing model

Keygen is the provisional licensing authority because it supports perpetual, timed, node-locked/floating, entitlements, machine activations, signed responses/files, offline licensing, webhooks, environments, and self-hosting options.

Initial policies:

- Trial: timed, one activation, strict first-activation start, bounded offline period.
- Personal: perpetual current-major entitlement, two active machines, non-commercial licence term.
- Pro: timed subscription, five active machines, commercial entitlement, bounded grace.
- Business: timed subscription, organisation ownership, ten base machines, transferable seats, optional signed offline/air-gapped file.

Use Keygen’s documented policies, environments, idempotency, signatures, and sandbox. Use server-side `fetch` behind a typed adapter rather than adopting an unofficial Node SDK. Secret/environment/product tokens stay server-side. Client integrations use only public IDs, licence-scoped credentials, or cryptographically signed material intended for embedding.

## Licence issuance

Provisioning key is stable and unique, for example `paddle:transaction:<id>:licence`. A retry must retrieve/update the same licence rather than create another.

The local record stores:

- Keygen licence ID and policy ID;
- owner user or organisation;
- product/plan mapping;
- status, issue/expiry/update-coverage times;
- safe key prefix/suffix for masked display;
- activation limit and projected active count;
- last reconciliation/version timestamps.

It does not store a duplicate raw key by default.

## Native enforcement/DRM direction

DRM is deterrence and entitlement enforcement, not a claim that software cannot be cracked.

- Native app signs in through OAuth/PKCE and asks the website API for its authorised licence context.
- Activation/validation occurs with Keygen using a licence-scoped/public-safe integration.
- Cache a signed, short-lived licence/lease or cryptographic licence file that the app can verify locally with an embedded public key.
- Signing private keys and admin tokens never ship in the app or website source.
- Store licence/refresh material in macOS Keychain.
- Existing paid customers receive a documented bounded offline/vendor-outage grace; new activations and privilege increases fail closed.
- Detect clock rollback and duplicate-machine abuse through vendor-supported mechanisms and server reconciliation, not invasive hidden data collection.
- Application shutdown/feature degradation on expiry must preserve user data and explain recovery.

## Device management

Account device records show a user-editable label, platform/architecture, activation time, last validation/seen time, status, and whether it is this device when safely known.

- Avoid raw serial numbers, MAC addresses, or full hardware fingerprints.
- Deactivation requires ownership and fresh auth; suspicious/bulk actions require MFA.
- Concurrent activation-limit races are handled atomically by licensing authority and reconciled locally.
- Business transfers are audited and rate limited.
- Support overrides are separate privileged actions with reason, expiry, and notification.

## Release and download contract

Every release manifest contains:

- semantic app version/build;
- release state (`draft`, `candidate`, `available`, `paused`, `recalled`);
- publication date;
- supported macOS range and architectures backed by the native release gate;
- artifact object/version ID, size, SHA-256, content type;
- Apple signing/notarisation evidence and team identity where appropriate;
- Sparkle/appcast signature/metadata if the native updater uses Sparkle;
- release-note ID, known limitations, minimum licence entitlement;
- reviewer/approval and rollback predecessor.

Artifacts are immutable, signed/notarised upstream, and uploaded under content/version-addressed keys. The website cannot mark a release available until hash, signature, notarisation, download, malware scan, and install/launch gates pass.

## Download behaviour

- `/download` always shows the current release state and verifiable metadata.
- Account downloads verify entitlement server-side and issue a short-lived signed URL or authorised distribution link.
- URL secrecy is not treated as DRM. The artifact itself remains signed and the app enforces entitlement.
- Never put licence/session credentials in a download query string.
- Support resumable downloads and clear checksum verification guidance.
- A recall invalidates new customer links and updates the public security/release notice; the native update plan determines installed-client remediation.

## Outage and reconciliation policy

| Failure                    | Safe behaviour                                                                               |
| -------------------------- | -------------------------------------------------------------------------------------------- |
| Paddle unavailable         | checkout/billing mutation paused; existing projected licences continue within policy         |
| Paddle webhook delayed     | show payment confirmation pending; reconciliation catches up; no duplicate purchase          |
| Keygen unavailable         | existing signed lease works until grace; new issuance/activation waits and is visibly queued |
| Object storage unavailable | block new download, preserve account/licence state, show retry/status guidance               |
| Email unavailable          | persist outbox and retry; do not lose verification/security notice intent                    |
| Local DB unavailable       | fail requests safely; do not fall back to browser/vendor data as authority                   |

## Legal/commercial gate

Before selling:

- UK consumer price/VAT presentation, digital-content cancellation consent, refund terms, EULA, privacy notice, and business terms receive qualified review.
- Paddle merchant-of-record responsibilities and PXEase’s own controller/support obligations are documented separately.
- “Perpetual”, “updates”, “commercial use”, “device”, “member”, “offline”, and “priority support” have precise contractual definitions.
- The site does not promise uptime, compatibility, or response times the operation cannot support.
