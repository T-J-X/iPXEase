import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountBilling } from "@/components/account/billing-view";
import {
  applyAccountCancellationAction,
  applyAccountPlanChangeAction,
  openAccountCustomerPortalAction,
  previewAccountCancellationAction,
  previewAccountPlanChangeAction,
} from "@/components/account/server/billing-actions";
import {
  toBillingInterruptionAccess,
  toBillingViewModel,
} from "@/components/account/server/billing-presentation";
import {
  readAccountEntitlementOverview,
  readBillingHistory,
  readBillingSummary,
  readPublicPricing,
} from "@/components/account/server/dependency-reads";
import { toProfilePageModel } from "@/components/account/server/auth-results";
import { readProfile } from "@/features/auth/public/profile";

export const metadata: Metadata = {
  title: "Billing · Account",
};

export default async function AccountBillingPage() {
  const profile = await readProfile();
  const profilePage = toProfilePageModel(profile, "/account/billing");

  if (profilePage.state === "access") {
    return <AccountAccessStateView state={profilePage.access} />;
  }

  const locale = profile.state === "success" ? profile.data.locale : "en-GB";
  const [summary, history, entitlement, pricing] = await Promise.all([
    readBillingSummary(),
    readBillingHistory(),
    readAccountEntitlementOverview(),
    readPublicPricing(locale),
  ]);

  if (summary.state === "interrupted") {
    return (
      <AccountAccessStateView state={toBillingInterruptionAccess(summary, "/account/billing")} />
    );
  }
  if (history.state === "interrupted") {
    return (
      <AccountAccessStateView state={toBillingInterruptionAccess(history, "/account/billing")} />
    );
  }
  if (entitlement.state === "interrupted") {
    return (
      <AccountAccessStateView
        state={toBillingInterruptionAccess(entitlement, "/account/billing")}
      />
    );
  }

  const model = toBillingViewModel(summary, history, pricing, entitlement);

  return (
    <AccountBilling
      applyCancellationAction={applyAccountCancellationAction}
      applyPlanChangeAction={applyAccountPlanChangeAction}
      model={model}
      openCustomerPortalAction={openAccountCustomerPortalAction}
      previewCancellationAction={previewAccountCancellationAction}
      previewPlanChangeAction={previewAccountPlanChangeAction}
    />
  );
}
