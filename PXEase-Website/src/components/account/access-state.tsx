import Link from "next/link";

import styles from "./account.module.css";
import { AccountNotice, AccountPageHeader } from "./account-frame";
import type { AccountReturnPath } from "./types";

export type AccountAccessState =
  | {
      readonly kind: "step_up_required";
      readonly requirement: "fresh_auth" | "mfa";
      readonly returnPath: AccountReturnPath;
    }
  | {
      readonly kind: "session_expired";
      readonly signInPath: string;
    }
  | {
      readonly kind: "forbidden";
      readonly requestId: string;
    }
  | {
      readonly kind: "offline";
      readonly requestId: string;
    }
  | {
      readonly kind: "error";
      readonly requestId: string;
    };

export function AccountAccessStateView({ state }: { readonly state: AccountAccessState }) {
  switch (state.kind) {
    case "step_up_required":
      return (
        <>
          <AccountPageHeader
            eyebrow="Identity confirmation required"
            title="Confirm your identity to continue"
            description={
              state.requirement === "mfa"
                ? "Complete multi-factor authentication before returning to this protected account view."
                : "Authenticate again before returning to this protected account view."
            }
          />
          <AccountNotice title="No account change was made">
            <p>
              The requested protected data remains hidden until the server confirms the required
              assurance.
            </p>
            <p>
              <Link
                className={styles.textLink}
                href={
                  state.requirement === "mfa"
                    ? `/two-factor?returnTo=${encodeURIComponent(state.returnPath)}`
                    : `/login?returnTo=${encodeURIComponent(state.returnPath)}`
                }
                prefetch={false}
              >
                Confirm identity
              </Link>
            </p>
          </AccountNotice>
        </>
      );
    case "session_expired":
      return (
        <>
          <AccountPageHeader
            eyebrow="Session ended"
            title="Your secure session ended"
            description="Sign in again before returning to protected account details or actions."
          />
          <AccountNotice title="No account change was made" role="alert">
            <p>
              Sensitive form values were not retained. You can safely start again after signing in.
            </p>
            <p>
              <Link className={styles.textLink} href={state.signInPath} prefetch={false}>
                Sign in again
              </Link>
            </p>
          </AccountNotice>
        </>
      );
    case "forbidden":
      return (
        <>
          <AccountPageHeader
            eyebrow="Access denied"
            title="This account action is not available"
            description="The server could not authorise this operation for the signed-in principal."
          />
          <RequestNotice
            detail="Return to the account overview or ask the account owner for help."
            requestId={state.requestId}
          />
        </>
      );
    case "offline":
      return (
        <>
          <AccountPageHeader
            eyebrow="Connection unavailable"
            title="Live account data is temporarily unavailable"
            description="IPXEase will not infer entitlement, licence, release or billing state from stale browser data."
          />
          <RequestNotice
            detail="Retry when the connection is restored. Existing local product data is not changed by this page."
            requestId={state.requestId}
          />
        </>
      );
    case "error":
      return (
        <>
          <AccountPageHeader
            eyebrow="Safe failure"
            title="The account control path failed safely"
            description="Protected details were not returned and no action was assumed successful."
          />
          <RequestNotice
            detail="Retry the request or give this reference to support."
            requestId={state.requestId}
          />
        </>
      );
    default:
      return unreachable(state);
  }
}

function RequestNotice({
  detail,
  requestId,
}: {
  readonly detail: string;
  readonly requestId: string;
}) {
  return (
    <AccountNotice title="Request stopped" role="alert">
      <p>{detail}</p>
      <p>
        Request reference:{" "}
        <span className={styles.requestId} translate="no">
          {requestId}
        </span>
      </p>
      <p>
        <Link className={styles.textLink} href="/account" prefetch={false}>
          Return to account overview
        </Link>
      </p>
    </AccountNotice>
  );
}

function unreachable(value: never): never {
  throw new Error(`Unsupported account access state: ${String(value)}`);
}
