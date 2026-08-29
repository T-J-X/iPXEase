import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import { AccountLicence } from "@/components/account/licence-view";
import { rotateAccountLicenceAction } from "@/components/account/server/licensing-actions";
import { toLicencePageModel } from "@/components/account/server/licensing-presentation";
import { getMaskedLicenceSummary } from "@/features/licensing/public/get-masked-licence-summary";

export const metadata: Metadata = {
  title: "Licence · Account",
};

export default async function AccountLicencePage() {
  const result = toLicencePageModel(
    await getMaskedLicenceSummary(),
    "/account/licence",
  );

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return (
    <AccountLicence
      licence={result.model}
      rotateLicenceAction={rotateAccountLicenceAction}
      rotateRequestKey={globalThis.crypto.randomUUID()}
    />
  );
}
