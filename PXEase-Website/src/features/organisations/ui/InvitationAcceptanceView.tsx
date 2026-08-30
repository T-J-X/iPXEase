import Link from "next/link";

import { AccountPageHeader } from "@/components/account/account-frame";

import { AcceptInvitationForm } from "./OrganisationForms";
import { OrganisationAuthorityBand } from "./OrganisationAuthorityBand";
import styles from "./organisation-account.module.css";

export function InvitationAcceptanceView({ invitationRef }: { invitationRef: string }) {
  const invitationIdempotencyKey = crypto.randomUUID();

  return (
    <div className={styles.page}>
      <AccountPageHeader
        eyebrow="Organisation invitation"
        title="Join an organisation"
        description="Use the verified account that received this invitation. Expired, used, mismatched and unknown invitations return the same private result."
      />
      <div className={styles.authorityFlow}>
        <OrganisationAuthorityBand
          id="invitation-identity-heading"
          label="Identity-bound action"
          title="Invitation checks happen on the server"
          description="The action reference does not identify a tenant or recipient in the browser."
          layout="feature"
        >
          <AcceptInvitationForm
            invitationRef={invitationRef}
            idempotencyKey={invitationIdempotencyKey}
          />
          <p className={styles.secondaryText}>
            Not signed in?{" "}
            <Link href="/login" prefetch={false}>
              Sign in first
            </Link>
            , then return to this email link.
          </p>
        </OrganisationAuthorityBand>
      </div>
    </div>
  );
}
