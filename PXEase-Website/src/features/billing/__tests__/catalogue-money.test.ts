import assert from "node:assert/strict";
import test from "node:test";

import {
  findLaunchOffer,
  toLaunchOfferCode,
  validateLaunchCatalogue,
} from "../domain/catalogue";
import { annualComparison, formatMinorUnits } from "../domain/money";
import { validatePaddleCatalogue } from "../jobs/validate-paddle-catalogue";
import {
  BILLING_TERMS,
  isBillingTerm,
  isLaunchOfferCode,
  isPublicOfferKey,
  parseLaunchOfferCode,
  PUBLIC_OFFER_KEYS,
} from "../public/offer-selection";
import {
  createFakeBillingHarness,
  fakeOffers,
} from "../__fixtures__/fake-runtime";

test("the four launch offers have a complete, unique mapping", () => {
  assert.deepEqual(validateLaunchCatalogue(fakeOffers), {
    valid: true,
    issues: [],
  });
  assert.equal(toLaunchOfferCode("personal", "monthly"), null);
  assert.equal(toLaunchOfferCode("pro", "annual"), "pro:annual");
  assert.equal(
    findLaunchOffer(fakeOffers, "business", "annual")?.code,
    "business:annual",
  );
});

test("public offer selection exports canonical runtime validators", () => {
  assert.deepEqual(PUBLIC_OFFER_KEYS, ["personal", "pro", "business"]);
  assert.deepEqual(BILLING_TERMS, ["one_time", "monthly", "annual"]);
  assert.equal(isPublicOfferKey("business"), true);
  assert.equal(isBillingTerm("annual"), true);
  assert.equal(isLaunchOfferCode("business:annual"), true);
  assert.deepEqual(parseLaunchOfferCode("pro:monthly"), {
    offerKey: "pro",
    billingTerm: "monthly",
  });
  assert.equal(parseLaunchOfferCode("personal:annual"), null);
});

test("catalogue validation detects missing and duplicate vendor mappings", () => {
  const malformed = [
    ...fakeOffers.slice(0, 3),
    { ...fakeOffers[2]!, code: "pro:annual" as const },
  ];
  const result = validateLaunchCatalogue(malformed);
  assert.equal(result.valid, false);
  assert(result.issues.some((issue) => issue.code === "missing_offer"));
  assert(result.issues.some((issue) => issue.code === "duplicate_offer"));

  const duplicatePrice = fakeOffers.map((offer, index) =>
    index === 1
      ? { ...offer, vendorPriceId: fakeOffers[0]!.vendorPriceId }
      : offer,
  );
  assert(
    validateLaunchCatalogue(duplicatePrice).issues.some(
      (issue) => issue.code === "duplicate_vendor_price",
    ),
  );
});

test("catalogue validation rejects identity and rights-policy enlargement", () => {
  const enlarged = fakeOffers.map((offer) =>
    offer.code === "personal:one_time"
      ? {
          ...offer,
          entitlementPolicy: {
            ...offer.entitlementPolicy,
            offlineEntitlement: "allowed" as const,
            maxDevices: 25,
          },
        }
      : offer,
  );
  const result = validateLaunchCatalogue(enlarged);
  assert.equal(result.valid, false);
  assert(
    result.issues.some((issue) => issue.code === "entitlement_policy_mismatch"),
  );
});

test("minor-unit formatting handles two- and zero-decimal Paddle currencies", () => {
  assert.equal(
    formatMinorUnits({ amount: "9900", currencyCode: "GBP" }, "en-GB"),
    "£99.00",
  );
  assert.equal(
    formatMinorUnits({ amount: "1500", currencyCode: "JPY" }, "ja-JP"),
    "￥1,500",
  );
  assert.equal(
    formatMinorUnits({ amount: "-5", currencyCode: "GBP" }, "en-GB"),
    "-£0.05",
  );
  assert.throws(() =>
    formatMinorUnits({ amount: "1.25", currencyCode: "GBP" }, "en-GB"),
  );
});

test("annual comparison uses integer minor units and rejects mixed currencies", () => {
  assert.deepEqual(
    annualComparison(
      { amount: "1500", currencyCode: "GBP" },
      { amount: "15000", currencyCode: "GBP" },
    ),
    {
      annualisedMonthly: { amount: "18000", currencyCode: "GBP" },
      savings: { amount: "3000", currencyCode: "GBP" },
    },
  );
  assert.equal(
    annualComparison(
      { amount: "1500", currencyCode: "GBP" },
      { amount: "15000", currencyCode: "USD" },
    ),
    null,
  );
});

test("read-only Paddle catalogue validation confirms amount and cadence", async () => {
  const harness = createFakeBillingHarness();
  assert.deepEqual(await validatePaddleCatalogue(harness.dependencies), {
    valid: true,
    drift: [],
  });

  harness.paddle.readCataloguePrices = async (ids) => {
    const prices =
      await createFakeBillingHarness().paddle.readCataloguePrices(ids);
    return prices.map((price, index) =>
      index === 0
        ? { ...price, unitPrice: { ...price.unitPrice, amount: "9800" } }
        : price,
    );
  };
  const drift = await validatePaddleCatalogue(harness.dependencies);
  assert.equal(drift.valid, false);
  assert(drift.drift.some((issue) => issue.code === "base_price_mismatch"));
});
