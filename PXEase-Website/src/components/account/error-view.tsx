"use client";

import Link from "next/link";

import { PrimaryButton } from "@/components/ui/Button";
import { isSafeRequestId } from "@/lib/security/safe-problem";

import styles from "./account.module.css";
import { AccountNotice, AccountPageHeader } from "./account-frame";

export function AccountErrorView({
  error,
  reset,
}: {
  readonly error: Error & { readonly digest?: string };
  readonly reset: () => void;
}) {
  // ASVS 16.5.1: never render error.message, stack, cause, or vendor details.
  const requestReference = isSafeRequestId(error.digest)
    ? error.digest
    : "Unavailable";

  return (
    <>
      <AccountPageHeader
        eyebrow="Safe failure"
        title="The account control path failed safely"
        description="Protected details were not returned and no action was assumed successful."
      />
      <AccountNotice title="Try the request again" role="alert">
        <p>
          If the problem continues, give the safe request reference to support.
        </p>
        <p>
          Request reference:{" "}
          <span className={styles.requestId} translate="no">
            {requestReference}
          </span>
        </p>
        <div className={styles.actionRow}>
          <PrimaryButton onClick={reset} type="button">
            Retry account request
          </PrimaryButton>
          <Link className={styles.textLink} href="/support" prefetch={false}>
            Contact support
          </Link>
        </div>
      </AccountNotice>
    </>
  );
}
