import Link from "next/link";

import { AcceptInvitationForm } from "./OrganisationForms";
import styles from "./organisation-account.module.css";

export function InvitationAcceptanceView({ invitationRef }: { invitationRef: string }) {
  return (
    <div className={styles.page}>
      <header className={styles.pageHeader}>
        <p className={styles.eyebrow}>Organisation invitation</p>
        <h1>Join an organisation</h1>
        <p className={styles.intro}>
          Sign in with the verified email address that received this invitation. For privacy,
          expired, used, mismatched, and unknown invitations return the same result.
        </p>
      </header>
      <section className={styles.panel}>
        <AcceptInvitationForm invitationRef={invitationRef} idempotencyKey={crypto.randomUUID()} />
        <p className={styles.secondaryText}>
          Not signed in?{" "}
          <Link href="/login" prefetch={false}>
            Sign in first
          </Link>
          , then return to this email link.
        </p>
      </section>
    </div>
  );
}
