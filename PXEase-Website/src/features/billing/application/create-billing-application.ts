import { findLaunchOffer, toLaunchOfferCode, validateLaunchCatalogue } from "../domain/catalogue";
import { BillingError, isBillingError } from "../domain/errors";
import { annualComparison, formatMinorUnits, parseMinorUnits } from "../domain/money";
import type {
  AccountBillingContext,
  AccountBillingSnapshot,
  BillingPrincipal,
  LaunchOffer,
  LaunchOfferCode,
} from "../domain/types";
import type { BillingActionOutcome, ProvisioningOutcome } from "../public/outcomes";
import type {
  GetBillingHistoryInput,
  GetBillingHistoryResult,
} from "../public/get-billing-history";
import type { PublicPricingOffer } from "../public/get-public-pricing";
import type { BillingSummary, GetBillingSummaryResult } from "../public/get-billing-summary";
import { customerPortalHandoffUrlFromDecision } from "../server/customer-portal-handoff-url";
import { digestTrustedBillingIdempotencyKey } from "../server/w05-billing-adapter";
import type { BillingApplication } from "./billing-application";
import type { BillingDependencies, PaddlePricePreviewLine } from "./ports";

const DEFAULT_RETRY_SECONDS = 30;
const HISTORY_PAGE_SIZE = 20;

function cadenceFor(offer: LaunchOffer): PublicPricingOffer["cadence"] {
  if (offer.billingTerm === "monthly") return "month";
  if (offer.billingTerm === "annual") return "year";
  return "once";
}

function splitOfferCode(code: LaunchOfferCode): {
  offerKey: LaunchOffer["offerKey"];
  billingTerm: LaunchOffer["billingTerm"];
} {
  switch (code) {
    case "personal:one_time":
      return { offerKey: "personal", billingTerm: "one_time" };
    case "pro:monthly":
      return { offerKey: "pro", billingTerm: "monthly" };
    case "pro:annual":
      return { offerKey: "pro", billingTerm: "annual" };
    case "business:annual":
      return { offerKey: "business", billingTerm: "annual" };
    default:
      throw new TypeError("Unsupported launch offer code");
  }
}

function canonicalLocale(locale: string): string | null {
  if (locale.length < 2 || locale.length > 35) return null;
  try {
    return Intl.getCanonicalLocales(locale)[0] ?? null;
  } catch {
    return null;
  }
}

function validOpaqueToken(value: string): boolean {
  return /^[A-Za-z0-9_-]{16,200}$/.test(value);
}

function validHistoryReference(value: string): boolean {
  return /^[A-Za-z0-9_-]{8,160}$/.test(value);
}

function isExpectedControlError(error: unknown): boolean {
  return (
    isBillingError(error) &&
    ["authentication_required", "access_denied", "fresh_auth_required", "invalid_input"].includes(
      error.code,
    )
  );
}

function supportReference(dependencies: BillingDependencies): string {
  return dependencies.requests.requestId();
}

function offerMatchesOwner(offer: LaunchOffer, context: AccountBillingContext): boolean {
  return (offer.offerKey === "business") === (context.organisationId !== null);
}

function canMutateSubscription(
  context: AccountBillingContext,
  snapshot: AccountBillingSnapshot,
): context is AccountBillingContext & {
  vendorSubscriptionId: string;
  subscriptionVersion: string;
} {
  return (
    context.vendorSubscriptionId !== null &&
    context.subscriptionVersion !== null &&
    snapshot.cancelEffectiveAt === null &&
    (snapshot.entitlementState === "active" || snapshot.entitlementState === "past_due_grace")
  );
}

async function authorizedPrincipal(
  dependencies: BillingDependencies,
  permission: Parameters<BillingDependencies["authorizer"]["requirePermission"]>[1],
  options?: Parameters<BillingDependencies["authorizer"]["requirePermission"]>[2],
): Promise<BillingPrincipal> {
  const principal = await dependencies.principals.requirePrincipal();
  await dependencies.authorizer.requirePermission(principal, permission, options);
  return principal;
}

async function accountContextForPrincipal(
  dependencies: BillingDependencies,
  principal: BillingPrincipal,
): Promise<AccountBillingContext> {
  const context = await dependencies.store.getAccountContext(principal);
  if (
    context.accountId !== principal.accountId ||
    context.organisationId !== principal.organisationId
  ) {
    throw new BillingError("access_denied", "Principal/account mapping mismatch", {
      httpStatus: 403,
    });
  }
  return context;
}

async function principalContext(
  dependencies: BillingDependencies,
  permission: Parameters<BillingDependencies["authorizer"]["requirePermission"]>[1],
  options?: Parameters<BillingDependencies["authorizer"]["requirePermission"]>[2],
): Promise<{ principal: BillingPrincipal; context: AccountBillingContext }> {
  const principal = await authorizedPrincipal(dependencies, permission, options);
  const context = await accountContextForPrincipal(dependencies, principal);
  return { principal, context };
}

async function offersForDefaultLocale(
  dependencies: BillingDependencies,
): Promise<readonly LaunchOffer[]> {
  const locale = dependencies.catalogue.supportedLocales()[0] ?? "en-GB";
  const offers = await dependencies.catalogue.launchOffers(locale);
  const validation = validateLaunchCatalogue(offers);
  if (!validation.valid) {
    throw new BillingError("catalogue_invalid", "Launch catalogue mapping is invalid", {
      httpStatus: 503,
    });
  }
  return offers;
}

async function billingSummaryForContext(
  dependencies: BillingDependencies,
  context: AccountBillingContext,
): Promise<GetBillingSummaryResult> {
  try {
    const snapshot = await dependencies.store.getAccountSnapshot(context.accountId);
    const offers = await offersForDefaultLocale(dependencies);
    const offer =
      snapshot.offerCode === null
        ? null
        : (offers.find((candidate) => candidate.code === snapshot.offerCode) ?? null);
    const mayMutate = canMutateSubscription(context, snapshot);
    const allowedPlanChangeOfferCodes: LaunchOfferCode[] = [];
    if (mayMutate) {
      for (const candidate of offers) {
        if (
          candidate.code !== context.activeOfferCode &&
          candidate.billingTerm !== "one_time" &&
          candidate.availability === "available" &&
          offerMatchesOwner(candidate, context)
        ) {
          allowedPlanChangeOfferCodes.push(candidate.code);
        }
      }
    }
    let recurringTotal: BillingSummary["recurringTotal"] = null;
    if (
      snapshot.subscriptionStatus !== "manual_review" &&
      offer !== null &&
      offer.billingTerm !== "one_time" &&
      context.vendorSubscriptionId !== null
    ) {
      try {
        const vendor = await dependencies.paddle.getSubscription({
          vendorSubscriptionId: context.vendorSubscriptionId,
          locale: context.locale,
        });
        if (vendor.recurringTotal !== null) {
          recurringTotal = {
            ...vendor.recurringTotal,
            cadence: offer.billingTerm === "monthly" ? "month" : "year",
          };
        }
      } catch {
        dependencies.telemetry.error("billing.summary_total_failed", {});
      }
    }
    const summary: BillingSummary = {
      plan:
        offer === null
          ? null
          : {
              offerKey: offer.offerKey,
              billingTerm: offer.billingTerm,
              displayName: offer.displayName,
            },
      subscriptionStatus: snapshot.subscriptionStatus,
      recurringTotal,
      nextBilledAt: snapshot.nextBilledAt,
      currentPeriodEndsAt: snapshot.currentPeriodEndsAt,
      cancellationEffectiveAt: snapshot.cancelEffectiveAt,
      lastReconciledAt: snapshot.lastReconciledAt,
      capabilities: {
        canOpenCustomerPortal:
          context.vendorCustomerId !== null &&
          snapshot.entitlementState !== "manual_review" &&
          snapshot.entitlementState !== "chargeback_hold",
        canPreviewPlanChange: allowedPlanChangeOfferCodes.length > 0,
        allowedPlanChangeOfferCodes,
        canPreviewCancellation: mayMutate,
      },
    };
    return snapshot.subscriptionStatus === "manual_review"
      ? {
          state: "manual_review",
          summary,
          supportReference: supportReference(dependencies),
        }
      : { state: "ready", summary };
  } catch {
    dependencies.telemetry.error("billing.summary_failed", {});
    return {
      state: "degraded",
      retryable: true,
      supportReference: supportReference(dependencies),
    };
  }
}

async function billingHistoryForContext(
  dependencies: BillingDependencies,
  context: AccountBillingContext,
  input: GetBillingHistoryInput,
): Promise<GetBillingHistoryResult> {
  try {
    if (context.vendorCustomerId === null) {
      return {
        state: "ready",
        source: "projection",
        items: [],
        nextCursor: null,
      };
    }
    const page = await dependencies.paddle.listTransactions({
      vendorCustomerId: context.vendorCustomerId,
      cursor: input.cursor ?? null,
      perPage: HISTORY_PAGE_SIZE,
      locale: context.locale,
    });
    const stored = await dependencies.store.cacheBillingHistory({
      accountId: context.accountId,
      vendorCustomerId: context.vendorCustomerId,
      page,
    });
    return {
      state: "ready",
      source: "paddle",
      items: stored.records.map((record) => ({
        reference: record.reference,
        occurredAt: record.occurredAt,
        description: record.description,
        status: record.status,
        formattedTotal: record.formattedTotal,
        invoiceAvailable: record.invoiceAvailable,
      })),
      nextCursor: stored.nextCursor,
    };
  } catch {
    dependencies.telemetry.error("billing.history_failed", {});
    if (context.vendorCustomerId !== null) {
      try {
        const cached = await dependencies.store.readBillingHistory({
          accountId: context.accountId,
          vendorCustomerId: context.vendorCustomerId,
          cursor: input.cursor ?? null,
          perPage: HISTORY_PAGE_SIZE,
        });
        if (cached !== null) {
          return {
            state: "ready",
            source: "projection",
            items: cached.records.map((record) => ({
              reference: record.reference,
              occurredAt: record.occurredAt,
              description: record.description,
              status: record.status,
              formattedTotal: record.formattedTotal,
              invoiceAvailable: record.invoiceAvailable,
            })),
            nextCursor: cached.nextCursor,
          };
        }
      } catch {
        dependencies.telemetry.error("billing.history_projection_failed", {});
      }
    }
    return {
      state: "degraded",
      retryable: true,
      supportReference: supportReference(dependencies),
    };
  }
}

function provisioningOutcome(
  snapshot: AccountBillingSnapshot,
  manualReviewReference: string,
): ProvisioningOutcome {
  switch (snapshot.entitlementState) {
    case null:
    case "pending_payment":
    case "expired":
    case "refunded":
    case "revoked":
      return { state: "not_entitled" };
    case "paid_provisioning":
      return {
        state: "provisioning",
        retryAfterSeconds: DEFAULT_RETRY_SECONDS,
      };
    case "active":
    case "past_due_grace":
    case "cancel_scheduled":
      return { state: "active" };
    case "chargeback_hold":
    case "manual_review":
      return {
        state: "manual_review",
        supportReference: manualReviewReference,
      };
    default:
      throw new TypeError("Unsupported entitlement projection state");
  }
}

function previewLineFor(
  offer: LaunchOffer,
  lines: readonly PaddlePricePreviewLine[],
): PaddlePricePreviewLine {
  const line = lines.find((candidate) => candidate.vendorPriceId === offer.vendorPriceId);
  if (line === undefined) {
    throw new BillingError("vendor_unavailable", "Paddle omitted a requested launch price", {
      retryable: true,
      httpStatus: 503,
    });
  }
  return line;
}

function paddleOffer(
  offer: LaunchOffer,
  line: PaddlePricePreviewLine,
  locale: string,
  comparisons: ReadonlyMap<LaunchOfferCode, PublicPricingOffer["annualComparison"]>,
): PublicPricingOffer {
  const hasTax = parseMinorUnits(line.tax) > 0n;
  return {
    offerKey: offer.offerKey,
    billingTerm: offer.billingTerm,
    displayName: offer.displayName,
    formattedTotal: line.formattedTotal,
    priceQualifier: offer.priceQualifier,
    currencyCode: line.total.currencyCode,
    cadence: cadenceFor(offer),
    taxDisclosure: {
      label: hasTax ? `Includes ${line.formattedTax} tax` : offer.fallback.taxDisclosure,
      inclusive: hasTax ? true : null,
    },
    annualComparison: comparisons.get(offer.code) ?? null,
    availability: offer.availability,
  };
}

function fallbackOffer(offer: LaunchOffer): PublicPricingOffer {
  const comparison =
    offer.fallback.formattedAnnualisedMonthly !== undefined &&
    offer.fallback.formattedSavings !== undefined
      ? {
          formattedAnnualisedMonthly: offer.fallback.formattedAnnualisedMonthly,
          formattedSavings: offer.fallback.formattedSavings,
        }
      : null;
  return {
    offerKey: offer.offerKey,
    billingTerm: offer.billingTerm,
    displayName: offer.displayName,
    formattedTotal: offer.fallback.formattedTotal,
    priceQualifier: offer.priceQualifier,
    currencyCode: offer.fallback.currencyCode,
    cadence: cadenceFor(offer),
    taxDisclosure: { label: offer.fallback.taxDisclosure, inclusive: null },
    annualComparison: comparison,
    availability: offer.availability,
  };
}

function comparisonsFor(
  offers: readonly LaunchOffer[],
  lines: readonly PaddlePricePreviewLine[],
  locale: string,
): ReadonlyMap<LaunchOfferCode, PublicPricingOffer["annualComparison"]> {
  const result = new Map<LaunchOfferCode, PublicPricingOffer["annualComparison"]>();
  const monthly = offers.find((offer) => offer.code === "pro:monthly");
  const annual = offers.find((offer) => offer.code === "pro:annual");
  if (monthly === undefined || annual === undefined) return result;
  const monthlyLine = previewLineFor(monthly, lines);
  const annualLine = previewLineFor(annual, lines);
  const comparison = annualComparison(monthlyLine.total, annualLine.total);
  if (comparison === null) return result;
  result.set("pro:annual", {
    formattedAnnualisedMonthly: formatMinorUnits(comparison.annualisedMonthly, locale),
    formattedSavings: formatMinorUnits(comparison.savings, locale),
  });
  return result;
}

function mutationFailure(
  dependencies: BillingDependencies,
  error: unknown,
  operation: string,
): BillingActionOutcome {
  const reference = supportReference(dependencies);
  if (isBillingError(error) && error.code === "ambiguous_vendor_result") {
    dependencies.telemetry.count("billing.vendor_ambiguous", { operation });
    return {
      state: "pending",
      retryAfterSeconds: DEFAULT_RETRY_SECONDS,
      supportReference: reference,
    };
  }
  dependencies.telemetry.error("billing.action_failed", { operation });
  return {
    state: "degraded",
    retryable: isBillingError(error) ? error.retryable : true,
    supportReference: reference,
  };
}

export function createBillingApplication(dependencies: BillingDependencies): BillingApplication {
  return {
    async getPublicPricing(input) {
      const locale = canonicalLocale(input.locale);
      const supportedLocales = dependencies.catalogue.supportedLocales();
      const matchingLocale =
        locale === null
          ? undefined
          : supportedLocales.find(
              (candidate) => candidate.toLocaleLowerCase() === locale.toLocaleLowerCase(),
            );
      if (matchingLocale === undefined) {
        return {
          state: "unsupported_locale",
          requestedLocale: input.locale.slice(0, 35),
          supportedLocales,
        };
      }

      let offers: readonly LaunchOffer[];
      try {
        offers = await dependencies.catalogue.launchOffers(matchingLocale);
        const validation = validateLaunchCatalogue(offers);
        if (!validation.valid) {
          dependencies.telemetry.count("billing.catalogue_invalid", {
            issueCount: validation.issues.length,
          });
          return {
            state: "error",
            retryable: false,
            supportReference: supportReference(dependencies),
          };
        }
      } catch {
        dependencies.telemetry.error("billing.catalogue_load_failed", {});
        return {
          state: "error",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }

      try {
        const location = await dependencies.requests.pricingLocation();
        const preview = await dependencies.paddle.previewPrices({
          vendorPriceIds: offers.map((offer) => offer.vendorPriceId),
          ...location,
        });
        const comparisons = comparisonsFor(offers, preview.lines, matchingLocale);
        return {
          state: "success",
          source: "paddle",
          locale: matchingLocale,
          offers: offers.map((offer) =>
            paddleOffer(offer, previewLineFor(offer, preview.lines), matchingLocale, comparisons),
          ),
          generatedAt: preview.generatedAt,
        };
      } catch {
        dependencies.telemetry.error("billing.price_preview_failed", {
          environment: dependencies.paddle.environment,
        });
        return {
          state: "fallback",
          source: "catalogue",
          locale: matchingLocale,
          offers: offers.map(fallbackOffer),
          retryAfterSeconds: DEFAULT_RETRY_SECONDS,
        };
      }
    },

    async initiateCheckout(input) {
      const offerCode = toLaunchOfferCode(input.offerKey, input.billingTerm);
      if (offerCode === null) {
        throw new BillingError("invalid_input", "Unsupported launch offer selection", {
          httpStatus: 400,
        });
      }
      const principal = await authorizedPrincipal(dependencies, "billing:manage", {
        freshAuthentication: true,
        stepUpOperation: "billing.change_subscription",
      });
      const [contextResult, offersResult] = await Promise.allSettled([
        accountContextForPrincipal(dependencies, principal),
        offersForDefaultLocale(dependencies),
      ]);
      if (contextResult.status === "rejected") throw contextResult.reason;
      if (offersResult.status === "rejected") throw offersResult.reason;
      const context = contextResult.value;
      const offers = offersResult.value;
      const offer = findLaunchOffer(offers, input.offerKey, input.billingTerm);
      if (offer === null) {
        throw new BillingError("offer_unavailable", "Offer is not configured", {
          httpStatus: 409,
        });
      }
      if (!offerMatchesOwner(offer, context)) {
        return {
          state: "unavailable",
          retryable: false,
          supportReference: supportReference(dependencies),
        };
      }
      if (offer.availability === "prelaunch_disabled") return { state: "prelaunch_disabled" };
      if (offer.availability !== "available") {
        return {
          state: "unavailable",
          retryable: false,
          supportReference: supportReference(dependencies),
        };
      }

      const idempotencyKeyDigest = digestTrustedBillingIdempotencyKey(
        dependencies.requests.idempotencyKey(`checkout:${offerCode}`),
      );
      const correlationId = dependencies.ids.next("checkout");
      const reservationResult = await dependencies.store.reserveCheckout({
        accountId: context.accountId,
        offerCode,
        idempotencyKeyDigest,
        correlationId,
        createdAt: dependencies.clock.now().toISOString(),
      });
      const reservation = reservationResult.reservation;
      if (reservation.status === "ready" && reservation.checkoutUrl !== null) {
        return {
          state: "ready",
          checkoutUrl: reservation.checkoutUrl,
          correlationId: reservation.correlationId,
          completionState: "pending_webhook",
        };
      }
      if (reservation.status === "pending_reconciliation") {
        return {
          state: "pending_reconciliation",
          correlationId: reservation.correlationId,
          retryAfterSeconds: DEFAULT_RETRY_SECONDS,
        };
      }
      if (!reservationResult.created) {
        return {
          state: "pending_reconciliation",
          correlationId: reservation.correlationId,
          retryAfterSeconds: DEFAULT_RETRY_SECONDS,
        };
      }

      try {
        const checkout = await dependencies.paddle.createCheckout({
          vendorCustomerId: context.vendorCustomerId,
          vendorPriceId: offer.vendorPriceId,
          correlationId: reservation.correlationId,
        });
        const checkoutHandoff = dependencies.handoffUrls.validateBrowserHandoff(
          checkout.checkoutUrl,
          "paddle.checkout",
        );
        if (!checkoutHandoff.allowed) {
          throw new BillingError("vendor_unavailable", "Paddle returned an invalid checkout URL", {
            retryable: true,
            httpStatus: 503,
          });
        }
        const ready = await dependencies.store.markCheckoutReady({
          correlationId: reservation.correlationId,
          vendorTransactionId: checkout.vendorTransactionId,
          checkoutUrl: checkoutHandoff.url,
        });
        return {
          state: "ready",
          checkoutUrl: ready.checkoutUrl!,
          correlationId: ready.correlationId,
          completionState: "pending_webhook",
        };
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        await dependencies.store.markCheckoutAmbiguous(reservation.correlationId);
        if (isBillingError(error) && error.code === "ambiguous_vendor_result") {
          dependencies.telemetry.count("billing.checkout_ambiguous", {
            environment: dependencies.paddle.environment,
          });
        } else {
          dependencies.telemetry.error("billing.checkout_failed", {
            environment: dependencies.paddle.environment,
          });
        }
        return {
          state: "pending_reconciliation",
          correlationId: reservation.correlationId,
          retryAfterSeconds: DEFAULT_RETRY_SECONDS,
        };
      }
    },

    async getAccountEntitlementOverview() {
      try {
        const { context } = await principalContext(dependencies, "billing:read");
        const snapshot = await dependencies.store.getAccountSnapshot(context.accountId);
        const offers = await offersForDefaultLocale(dependencies);
        const offer =
          snapshot.offerCode === null
            ? null
            : (offers.find((candidate) => candidate.code === snapshot.offerCode) ?? null);
        const reviewReference = supportReference(dependencies);
        const overview = {
          plan:
            offer === null
              ? null
              : {
                  offerKey: offer.offerKey,
                  billingTerm: offer.billingTerm,
                  displayName: offer.displayName,
                },
          entitlement: provisioningOutcome(snapshot, reviewReference),
          entitlementState: snapshot.entitlementState,
          accessEndsAt: snapshot.currentPeriodEndsAt,
          graceEndsAt: snapshot.graceEndsAt,
          cancellationEffectiveAt: snapshot.cancelEffectiveAt,
        };
        return snapshot.entitlementState === "manual_review" ||
          snapshot.entitlementState === "chargeback_hold"
          ? {
              state: "manual_review",
              overview,
              supportReference: reviewReference,
            }
          : { state: "ready", overview };
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.overview_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async getBillingSummary() {
      try {
        const { context } = await principalContext(dependencies, "billing:read");
        return await billingSummaryForContext(dependencies, context);
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.summary_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async getBillingHistory(input) {
      if (input.cursor !== undefined && !validOpaqueToken(input.cursor)) {
        throw new BillingError("invalid_input", "Invalid billing history cursor", {
          httpStatus: 400,
        });
      }
      try {
        const { context } = await principalContext(dependencies, "billing:read");
        return await billingHistoryForContext(dependencies, context, input);
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.history_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async getOrganisationBillingProjection(input) {
      if (input.cursor !== undefined && !validOpaqueToken(input.cursor)) {
        throw new BillingError("invalid_input", "Invalid billing history cursor", {
          httpStatus: 400,
        });
      }
      try {
        const { context } = await principalContext(dependencies, "billing:read");
        if (context.organisationId === null) {
          throw new BillingError("access_denied", "Organisation billing context required", {
            httpStatus: 403,
          });
        }
        const [summary, history] = await Promise.all([
          billingSummaryForContext(dependencies, context),
          billingHistoryForContext(dependencies, context, input),
        ]);
        if (summary.state === "degraded") return summary;
        return summary.state === "manual_review"
          ? {
              state: "manual_review",
              organisationId: context.organisationId,
              summary: summary.summary,
              history,
              supportReference: summary.supportReference,
            }
          : {
              state: "ready",
              organisationId: context.organisationId,
              summary: summary.summary,
              history,
            };
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.organisation_projection_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async getInvoiceHandoff(input) {
      if (!validHistoryReference(input.reference)) {
        throw new BillingError("invalid_input", "Invalid invoice reference", {
          httpStatus: 400,
        });
      }
      try {
        const { context } = await principalContext(dependencies, "billing:read", {
          freshAuthentication: true,
        });
        const transaction = await dependencies.store.resolveInvoiceReference({
          accountId: context.accountId,
          reference: input.reference,
        });
        if (transaction === null) return { state: "not_found" };
        const handoff = await dependencies.paddle.getInvoice(transaction);
        if (!dependencies.handoffUrls.isTrustedInvoice(handoff.url)) {
          throw new Error("Invalid invoice URL");
        }
        return { state: "ready", ...handoff };
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.invoice_handoff_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async createCustomerPortalHandoff() {
      try {
        const { context } = await principalContext(dependencies, "billing:manage", {
          freshAuthentication: true,
          stepUpOperation: "billing.change_subscription",
        });
        if (context.vendorCustomerId === null) return { state: "not_available" };
        const snapshot = await dependencies.store.getAccountSnapshot(context.accountId);
        if (
          snapshot.entitlementState === "manual_review" ||
          snapshot.entitlementState === "chargeback_hold"
        ) {
          return {
            state: "manual_review",
            supportReference: supportReference(dependencies),
          };
        }
        const handoff = await dependencies.paddle.createCustomerPortalSession({
          vendorCustomerId: context.vendorCustomerId,
          vendorSubscriptionId: context.vendorSubscriptionId,
        });
        const portalUrl = customerPortalHandoffUrlFromDecision(
          dependencies.handoffUrls.validateBrowserHandoff(handoff.url, "paddle.portal"),
        );
        if (portalUrl === null) {
          throw new Error("Invalid customer portal URL");
        }
        return { state: "ready", ...handoff, url: portalUrl };
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.portal_handoff_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async previewPlanChange(input) {
      const offerCode = toLaunchOfferCode(input.offerKey, input.billingTerm);
      if (offerCode === null) {
        throw new BillingError("invalid_input", "Unsupported plan selection", {
          httpStatus: 400,
        });
      }
      try {
        const { context } = await principalContext(dependencies, "billing:manage");
        const snapshot = await dependencies.store.getAccountSnapshot(context.accountId);
        if (
          snapshot.cancelEffectiveAt !== null ||
          snapshot.entitlementState === "cancel_scheduled"
        ) {
          return { state: "not_available", reason: "unsupported_change" };
        }
        if (!canMutateSubscription(context, snapshot)) {
          return { state: "not_available", reason: "no_subscription" };
        }
        if (context.activeOfferCode === offerCode) {
          return { state: "not_available", reason: "same_plan" };
        }
        const offers = await offersForDefaultLocale(dependencies);
        const offer = findLaunchOffer(offers, input.offerKey, input.billingTerm);
        if (
          offer === null ||
          offer.billingTerm === "one_time" ||
          offer.availability !== "available" ||
          !offerMatchesOwner(offer, context)
        ) {
          return { state: "not_available", reason: "unsupported_change" };
        }
        const preview = await dependencies.paddle.previewSubscriptionChange({
          vendorSubscriptionId: context.vendorSubscriptionId,
          vendorPriceId: offer.vendorPriceId,
        });
        if (preview.subscriptionVersion !== context.subscriptionVersion) {
          return {
            state: "degraded",
            retryable: true,
            supportReference: supportReference(dependencies),
          };
        }
        const now = dependencies.clock.now();
        const expiresAt = new Date(
          now.getTime() + dependencies.previewTtlSeconds * 1_000,
        ).toISOString();
        const token = dependencies.ids.next("change-preview");
        await dependencies.store.saveMutationPreview({
          token,
          kind: "plan_change",
          accountId: context.accountId,
          subscriptionVersion: preview.subscriptionVersion,
          targetOfferCode: offer.code,
          effectiveAt: preview.effectiveAt,
          expiresAt,
          consumedAt: null,
        });
        return {
          state: "ready",
          previewToken: token,
          target: {
            offerKey: offer.offerKey,
            billingTerm: offer.billingTerm,
            displayName: offer.displayName,
          },
          chargeNow:
            preview.immediateCharge === null
              ? null
              : {
                  formattedTotal: preview.immediateCharge.formattedTotal,
                  taxDisclosure: preview.immediateCharge.taxDisclosure,
                },
          nextCharge:
            preview.nextCharge === null
              ? null
              : {
                  formattedTotal: preview.nextCharge.formattedTotal,
                  at: preview.nextCharge.at,
                  taxDisclosure: preview.nextCharge.taxDisclosure,
                },
          effectiveAt: preview.effectiveAt,
          expiresAt,
        };
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.change_preview_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async changePlan(input) {
      if (!validOpaqueToken(input.previewToken)) {
        throw new BillingError("invalid_input", "Invalid plan-change preview token", {
          httpStatus: 400,
        });
      }
      const { context } = await principalContext(dependencies, "billing:manage", {
        freshAuthentication: true,
        stepUpOperation: "billing.change_subscription",
      });
      const snapshot = await dependencies.store.getAccountSnapshot(context.accountId);
      if (!canMutateSubscription(context, snapshot)) {
        return {
          state: "manual_review",
          supportReference: supportReference(dependencies),
        };
      }
      const preview = await dependencies.store.consumeMutationPreview({
        token: input.previewToken,
        kind: "plan_change",
        accountId: context.accountId,
        now: dependencies.clock.now().toISOString(),
        expectedSubscriptionVersion: context.subscriptionVersion,
      });
      if (preview === null || preview.targetOfferCode === null) return { state: "preview_expired" };
      try {
        const selection = splitOfferCode(preview.targetOfferCode);
        const offers = await offersForDefaultLocale(dependencies);
        const offer = findLaunchOffer(offers, selection.offerKey, selection.billingTerm);
        if (
          offer === null ||
          offer.availability !== "available" ||
          !offerMatchesOwner(offer, context)
        ) {
          return {
            state: "manual_review",
            supportReference: supportReference(dependencies),
          };
        }
        await dependencies.paddle.applySubscriptionChange({
          vendorSubscriptionId: context.vendorSubscriptionId,
          vendorPriceId: offer.vendorPriceId,
        });
        return { state: "applied", effectiveAt: preview.effectiveAt };
      } catch (error) {
        return mutationFailure(dependencies, error, "plan_change");
      }
    },

    async previewCancellation() {
      try {
        const { context } = await principalContext(dependencies, "billing:manage");
        const snapshot = await dependencies.store.getAccountSnapshot(context.accountId);
        if (
          snapshot.cancelEffectiveAt !== null ||
          snapshot.entitlementState === "cancel_scheduled"
        ) {
          return { state: "not_available", reason: "already_scheduled" };
        }
        if (!canMutateSubscription(context, snapshot)) {
          return { state: "not_available", reason: "no_subscription" };
        }
        const vendor = await dependencies.paddle.getSubscription({
          vendorSubscriptionId: context.vendorSubscriptionId,
        });
        if (vendor.cancellationEffectiveAt !== null) {
          return { state: "not_available", reason: "already_scheduled" };
        }
        if (vendor.currentPeriodEndsAt === null || vendor.version !== context.subscriptionVersion) {
          return {
            state: "degraded",
            retryable: true,
            supportReference: supportReference(dependencies),
          };
        }
        const now = dependencies.clock.now();
        const expiresAt = new Date(
          now.getTime() + dependencies.previewTtlSeconds * 1_000,
        ).toISOString();
        const token = dependencies.ids.next("cancel-preview");
        await dependencies.store.saveMutationPreview({
          token,
          kind: "cancellation",
          accountId: context.accountId,
          subscriptionVersion: vendor.version,
          targetOfferCode: null,
          effectiveAt: vendor.currentPeriodEndsAt,
          expiresAt,
          consumedAt: null,
        });
        return {
          state: "ready",
          previewToken: token,
          accessEndsAt: vendor.currentPeriodEndsAt,
          effectiveAt: vendor.currentPeriodEndsAt,
          expiresAt,
          effect: "cancel_at_period_end",
        };
      } catch (error) {
        if (isExpectedControlError(error)) throw error;
        dependencies.telemetry.error("billing.cancel_preview_failed", {});
        return {
          state: "degraded",
          retryable: true,
          supportReference: supportReference(dependencies),
        };
      }
    },

    async cancelSubscription(input) {
      if (!validOpaqueToken(input.previewToken)) {
        throw new BillingError("invalid_input", "Invalid cancellation preview token", {
          httpStatus: 400,
        });
      }
      const { context } = await principalContext(dependencies, "billing:manage", {
        freshAuthentication: true,
        stepUpOperation: "billing.change_subscription",
      });
      const snapshot = await dependencies.store.getAccountSnapshot(context.accountId);
      if (!canMutateSubscription(context, snapshot)) {
        return {
          state: "manual_review",
          supportReference: supportReference(dependencies),
        };
      }
      const preview = await dependencies.store.consumeMutationPreview({
        token: input.previewToken,
        kind: "cancellation",
        accountId: context.accountId,
        now: dependencies.clock.now().toISOString(),
        expectedSubscriptionVersion: context.subscriptionVersion,
      });
      if (preview === null) return { state: "preview_expired" };
      try {
        const updated = await dependencies.paddle.cancelAtPeriodEnd({
          vendorSubscriptionId: context.vendorSubscriptionId,
        });
        return {
          state: "applied",
          effectiveAt: updated.cancellationEffectiveAt ?? preview.effectiveAt,
        };
      } catch (error) {
        return mutationFailure(dependencies, error, "cancellation");
      }
    },
  };
}
