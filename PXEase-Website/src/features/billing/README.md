# IPXEase Paddle commerce

This subtree owns Paddle catalogue validation, localized price previews, checkout correlation,
principal-scoped billing actions, webhook ingress/projection, entitlement outbox input, and
reconciliation. Paddle remains money and subscription truth. A redirect, browser field, or
client-visible checkout result never grants access.

## Server composition

W00 installs the feature once through:

- `@/features/billing/server/install-billing-feature`
- export `installBillingFeature({ dependencies, httpSecurity })`

The required adapters are defined by `BillingDependencies` in
`@/features/billing/application/ports`:

- W03 supplies `LaunchCatalogue`; descriptions, fallback labels, base prices, and entitlement
  policy are projected from its canonical catalogue rather than duplicated here.
- W05 supplies `BillingStore`; receipt uniqueness, per-resource event cursor checks, projection
  revision, and outbox insertion must be one durable transaction. W16 maps W05's nullable
  `BillingCurrentEntitlementProjection` and distinct `BillingReconciliationEvidence` exactly;
  reconciliation never fabricates a Paddle webhook.
- W07 supplies `PrincipalProvider`, `BillingAuthorizer`, and `BillingHttpSecurity`; account and
  organization ownership always derive from the authenticated principal.
- W01 installs exact Paddle Node SDK 3.10.0. Paddle JS 1.6.5 is used only by an approved UI
  consumer if an overlay is later selected; current checkout returns a server-approved URL.

No production module imports the in-memory fixtures. They exist only under `__fixtures__` and
`__tests__`. Every callable public billing module imports W01's locked `server-only` marker; the
offer validators and durable W17 event parser remain universal by design.

## Direct public consumer modules

W10 pricing and checkout:

- `@/features/billing/public/get-public-pricing`
  - `getPublicPricing`
  - `GetPublicPricing`, `GetPublicPricingInput`, `GetPublicPricingResult`, `PublicPricingOffer`
- `@/features/billing/public/initiate-checkout`
  - `initiateCheckout`
  - `InitiateCheckout`, `InitiateCheckoutInput`, `InitiateCheckoutResult`
- `@/features/billing/public/offer-selection`
  - `PublicOfferKey`, `BillingTerm`, `LaunchOfferCode`
  - `PUBLIC_OFFER_KEYS`, `BILLING_TERMS`, `LAUNCH_OFFER_CODES`
  - `isPublicOfferKey`, `isBillingTerm`, `isLaunchOfferCode`, `parseLaunchOfferCode`

`GetPublicPricingResult` is discriminated across `loading`, `success`, `fallback`, `error`, and
`unsupported_locale`. Each offer includes a Paddle-formatted total, cadence, tax disclosure,
locale/source at result level, annual comparison where applicable, and an `exact`/`from`
qualifier. It contains no Paddle IDs. Checkout input contains only `offerKey` and `billingTerm`;
the ready result contains only a server-approved HTTPS checkout URL, local correlation ID, and
`completionState: "pending_webhook"`.

W14 account and billing:

- `@/features/billing/public/get-account-entitlement-overview`
  - `getAccountEntitlementOverview`
  - `GetAccountEntitlementOverview`, `GetAccountEntitlementOverviewResult`
  - `AccountEntitlementOverview`, `EntitlementState`
- `@/features/billing/public/get-billing-summary`
  - `getBillingSummary`
  - `GetBillingSummary`, `GetBillingSummaryResult`, `BillingSummary`
- `@/features/billing/public/get-billing-history`
  - `getBillingHistory`
  - `GetBillingHistory`, `GetBillingHistoryInput`, `GetBillingHistoryResult`
- `@/features/billing/public/get-invoice-handoff`
  - `getInvoiceHandoff`
  - `GetInvoiceHandoff`, `GetInvoiceHandoffInput`, `GetInvoiceHandoffResult`
- `@/features/billing/public/create-customer-portal-handoff`
  - `createCustomerPortalHandoff`
  - `CreateCustomerPortalHandoff`, `CreateCustomerPortalHandoffResult`
  - `CustomerPortalHandoffUrl`
- `@/features/billing/public/preview-plan-change`
  - `previewPlanChange`
  - `PreviewPlanChange`, `PreviewPlanChangeInput`, `PreviewPlanChangeResult`
- `@/features/billing/public/change-plan`
  - `changePlan`
  - `ChangePlan`, `ChangePlanInput`, `ChangePlanResult`
- `@/features/billing/public/preview-cancellation`
  - `previewCancellation`
  - `PreviewCancellation`, `PreviewCancellationResult`
- `@/features/billing/public/cancel-subscription`
  - `cancelSubscription`
  - `CancelSubscription`, `CancelSubscriptionInput`, `CancelSubscriptionResult`
- `@/features/billing/public/outcomes`
  - `ProvisioningOutcome`, `BillingActionOutcome`
- `@/features/billing/public/billing-interruption`
  - `captureBillingInterruption`, `toBillingInterruption`
  - `BillingInterruption`, `BillingInterruptionFailure`, `BillingResultWithInterruption`

`AccountEntitlementOverview.entitlementState` is the authoritative frozen billing state and is
not inferred from provisioning health. Access, grace, and cancellation dates are explicit.
Those fields remain present when the outer result is `manual_review`, including for
`chargeback_hold`; the billing summary likewise retains its projection while identifying the
manual-review outcome.
`BillingSummary.recurringTotal` is server-localized; `null` explicitly means no recurring
subscription or a safely unavailable Paddle total, so the UI may render “Not available.” Portal,
history, invoice, change, and cancellation functions accept no owner/customer/organization/
amount/Paddle identifiers. Change and cancellation actions accept only a short-lived,
single-use, account-bound preview token and require fresh authentication.
`BillingSummary.capabilities` explicitly supplies `canOpenCustomerPortal`,
`canPreviewPlanChange`, `allowedPlanChangeOfferCodes`, and `canPreviewCancellation`; a consumer
does not infer them from status or public pricing. The target list is empty whenever plan-change
preview is unavailable and contains only canonical launch offer codes selected for the current
authenticated context. Preview availability is still revalidated server-side, and races return
typed `not_available` outcomes. Preview calls require normal billing permission; portal and apply
calls require fresh authentication. `CustomerPortalHandoffUrl` is nominal and can be minted only
inside W16 after W07 returns an allowed decision for the exact `paddle.portal` purpose.

W14 server actions wrap calls with `captureBillingInterruption(() => publicFunction(...))`, then
pass `interruption.failure` directly to W07's `mapSecurityFailure` and pass that problem to
`problemActionResult`. The adapter carries only allowlisted W07 `SecurityFailure` codes, exposes
no error message/cause, preserves `object_not_found_or_forbidden`, and rethrows unknown failures
for the server boundary to handle generically. Validated form fields use W07's
`validation_failed`/`validationActionResult` path before calling W16.

W15's Business organisation screen uses the same canonical server-only modules:

- coherent plan, renewal, and invoice-row batch:
  `@/features/billing/public/get-organisation-billing-projection` exports
  `getOrganisationBillingProjection`, `GetOrganisationBillingProjection`, and
  `GetOrganisationBillingProjectionResult` plus `OrganisationBillingProjection`
  (`billing:read`)
- invoice URL handoff: `getInvoiceHandoff` (`billing:read` plus fresh authentication)
- portal URL handoff: `createCustomerPortalHandoff` (`billing:manage` plus the W07
  `billing.change_subscription` step-up policy)

The W05 context adapter must resolve both account and organisation from the principal; W16 also
rejects any context whose account or organisation differs from that principal. History exposes
only application-owned `reference` values, and the two URL handoffs accept no vendor identifier.
The organisation batch resolves and authorises one principal/context for both reads and returns
that application `organisationId`, allowing W15 to compare it with its W13 snapshot before
rendering. Separate no-argument summary/history reads make no cross-call stability guarantee.

W17 licensing input:

- `@/features/billing/public/billing-entitlement-event`
  - W05-authoritative `BILLING_ENTITLEMENT_CHANGED_V1`
  - W05-authoritative `BillingEntitlementEventV1`, `BillingEntitlementTransitionReason`
  - `BillingEntitlementEventIdentity`, `makeBillingEntitlementEventId`
  - `parseBillingEntitlementEventV1`, `isBillingEntitlementEventV1`

The durable event contains stable event/idempotency identity, owner kind/id, plan, billing term,
original `validFrom`, access expiry, purchased current-major boundary, offline policy, maximum
devices, authoritative state, prior state, transition reason, source occurrence/resource version,
monotonic projection version, and reconciliation cursor. Refund and chargeback transitions are
`refunded` and `chargeback_hold`. W17 consumes the outbox event idempotently and does not infer
payment from checkout completion. The production current-major value is projected from W03 and
the canonical release policy; W16 never infers it from a browser or Paddle product label.

The runtime parser owns durable JSON validation and the launch policy envelope: Personal is a
perpetual-current-major account entitlement for 2 devices with no offline entitlement; Pro is a
timed account entitlement for 5 devices with no offline entitlement; Business is a timed
organization entitlement for 10 devices and may carry optional offline entitlement when the
canonical policy enables it.

Checkout request correlation and idempotency are separate. W16 hashes only the trusted
server-side `RequestMetadataProvider.idempotencyKey(...)` into W05's `idempotencyKeyDigest`;
`requestId` remains correlation and is never substituted as idempotency authority.

W20 durable jobs:

- `@/features/billing/jobs/process-paddle-events` export `processPaddleEvents`
- `@/features/billing/jobs/reconcile-paddle` export `reconcilePaddle`
- `@/features/billing/jobs/validate-paddle-catalogue` export `validatePaddleCatalogue`

W20 owns job route authentication, scheduling, and durable invocation. `processPaddleEvents`
expects W05 claims to use `FOR UPDATE SKIP LOCKED`; it performs no Paddle call inside a database
transaction. `reconcilePaddle` performs vendor reads before the store applies a convergence
transaction. W28 may call the same read-only catalogue validator as a release gate.

## Owned route adapters

- `GET /api/public/pricing`
- `POST /api/billing/checkout`
- `GET /api/billing/overview`
- `GET /api/billing/summary`
- `GET /api/billing/history`
- `GET /api/billing/invoices/[reference]`
- `POST /api/billing/portal`
- `POST /api/billing/subscription/change/preview`
- `POST /api/billing/subscription/change/apply`
- `POST /api/billing/subscription/cancel/preview`
- `POST /api/billing/subscription/cancel/apply`
- `POST /api/webhooks/paddle`

All user routes use the W07-backed HTTP guard. Mutation bodies reject unexpected fields. The
webhook route reads a bounded raw body, verifies Paddle's timestamp and signature through the
official SDK, commits the unique receipt, and returns the same success class for a valid duplicate.
An event-ID/body-digest conflict is durably marked for manual review and also receives that success
class to prevent retry amplification. Projection is off the acknowledgement path.

At Phase B composition, W13 resolves the live session/membership on every call and the W16
authorizer adapts it with W07's `createAuthorizationPrincipal`. Personal object checks use
`{ ownerSubjectId: principal.subjectId }`; organisation checks use `{ organisationId }`.
`billing:read` protects views and `billing:manage` protects checkout, portal, and subscription
mutations. Checkout, portal, and subscription changes all evaluate and require W07's
`billing.change_subscription` step-up. The route security adapter binds W07's same-origin/CSRF
checks, exact billing rate-limit policies, purpose-specific external handoff validation,
`PRIVATE_NO_STORE_HEADERS`, and closed billing audit events. Those shared adapters are deliberately
not duplicated in this Phase A subtree.

The exact W07 bindings are `createAuthorizationPrincipal`, `authorizeObject`, and
`requireAuthorization` from `@/lib/security/authorize`; `evaluateStepUp` and `requireStepUp` from
`@/lib/security/fresh-auth`; `verifyBrowserMutation`/`verifySameOriginMutationIntent` from
`@/lib/security/origin`; and `consumeRateLimit` with `AtomicRateLimitStore` from
`@/lib/security/rate-limit`. Mutation policies are exactly `billing.checkout.create`,
`billing.portal.create`, and `billing.subscription.change`. Checkout and portal handoffs use
`validateExternalHandoffUrl` with separate `paddle.checkout`/`paddle.portal` policies. Public
interruptions go through `mapSecurityFailure` then `problemActionResult` from
`@/lib/security/safe-problem`; object absence/denial remains
`object_not_found_or_forbidden`, never a generic permission message.

`SafeBillingTelemetry` accepts only a fixed event name and scalar allowlisted attributes. It does
not accept an `Error`, raw Paddle payload, URL, customer identifier, or payment object, preventing
an observability adapter from serializing vendor details accidentally.

At the freeze, Paddle's official API reference and Node SDK expose no per-request idempotency
option for these mutation methods. W16 therefore provides application idempotency durably: an
account-scoped checkout reservation or one-use, account/version-bound mutation preview is
committed before the vendor call. Checkout correlation is sent in `custom_data`; ambiguous or
in-flight mutations are reconciliation candidates before any retry. W16 never blindly repeats an
ambiguous Paddle mutation.
