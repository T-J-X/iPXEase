import type { Metadata } from "next";

import { AccountAccessStateView } from "@/components/account/access-state";
import {
  changeAccountPasswordAction,
  deleteAccountPasskeyAction,
  disableAccountTotpAction,
  revokeAccountSessionAction,
  revokeOtherAccountSessionsAction,
} from "@/components/account/server/auth-actions";
import { toSecurityPageModel } from "@/components/account/server/auth-results";
import { AccountSecurity } from "@/components/account/security-view";
import { readSecuritySummary } from "@/features/auth/public/security";
import { listSessions } from "@/features/auth/public/sessions";

export const metadata: Metadata = {
  title: "Security · Account",
};

export default async function AccountSecurityPage() {
  const [summary, sessions] = await Promise.all([
    readSecuritySummary(),
    listSessions(),
  ]);
  const result = toSecurityPageModel(summary, sessions, "/account/security");

  if (result.state === "access") {
    return <AccountAccessStateView state={result.access} />;
  }

  return (
    <AccountSecurity
      changePasswordAction={changeAccountPasswordAction}
      deletePasskeyAction={deleteAccountPasskeyAction}
      disableTotpAction={disableAccountTotpAction}
      model={result.model}
      revokeOtherSessionsAction={revokeOtherAccountSessionsAction}
      revokeSessionAction={revokeAccountSessionAction}
    />
  );
}
