import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountOverview } from "@/components/account/overview-view";
import { toProfilePageModel } from "@/components/account/server/auth-results";
import { toBillingInterruptionAccess } from "@/components/account/server/billing-presentation";
import { toOverviewPageModel } from "@/components/account/server/overview-presentation";
import { readProfile } from "@/features/auth/public/profile";
import { captureBillingInterruption } from "@/features/billing/public/billing-interruption";
import { getAccountEntitlementOverview } from "@/features/billing/public/get-account-entitlement-overview";
import { getMaskedLicenceSummary } from "@/features/licensing/public/get-masked-licence-summary";
import { getCurrentAccountDownload } from "@/features/releases/public/account-download-actions";

export const metadata: Metadata = {
  title: "Overview · Account",
};

export default async function AccountOverviewPage() {
  const profile = await readProfile();
  const profilePage = toProfilePageModel(profile, "/account");
  if (profilePage.state === "access") {
    return <AccountAccessStateView state={profilePage.access} />;
  }

  const [entitlement, licence, download] = await Promise.all([
    captureBillingInterruption(() => getAccountEntitlementOverview()),
    getMaskedLicenceSummary(),
    getCurrentAccountDownload(),
  ]);

  if (entitlement.state === "interrupted") {
    return (
      <AccountAccessStateView
        state={toBillingInterruptionAccess(entitlement, "/account")}
      />
    );
  }

  const result = toOverviewPageModel(profile, entitlement, licence, download);

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return <AccountOverview overview={result.model} />;
}
