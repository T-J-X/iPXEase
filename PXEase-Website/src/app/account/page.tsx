import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountOverview } from "@/components/account/overview-view";
import { toProfilePageModel } from "@/components/account/server/auth-results";
import { toBillingInterruptionAccess } from "@/components/account/server/billing-presentation";
import {
  readAccountEntitlementOverview,
  readMaskedLicenceSummary,
} from "@/components/account/server/dependency-reads";
import { toOverviewPageModel } from "@/components/account/server/overview-presentation";
import { readProfile } from "@/features/auth/public/profile";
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
    readAccountEntitlementOverview(),
    readMaskedLicenceSummary(),
    getCurrentAccountDownload(),
  ]);

  if (entitlement.state === "interrupted") {
    return <AccountAccessStateView state={toBillingInterruptionAccess(entitlement, "/account")} />;
  }

  const result = toOverviewPageModel(profile, entitlement, licence, download);

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return <AccountOverview overview={result.model} />;
}
