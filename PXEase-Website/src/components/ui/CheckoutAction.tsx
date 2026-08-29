import type { ReactNode } from "react";

import { Notice } from "./Notice";
import { SkeletonText } from "./Skeleton";
import styles from "./commerce.module.css";

export type CheckoutActionProps =
  | {
      action: ReactNode;
      note?: ReactNode;
      state: "ready";
    }
  | {
      label?: string;
      state: "pending";
    }
  | {
      message: ReactNode;
      recovery?: ReactNode;
      state: "unavailable";
    }
  | {
      message: ReactNode;
      recovery?: ReactNode;
      state: "error";
    };

export function CheckoutAction(props: CheckoutActionProps) {
  if (props.state === "pending") {
    return (
      <output aria-busy="true" className={styles.checkout}>
        <span className="ipx-sr-only">
          {props.label ?? "Preparing checkout…"}
        </span>
        <SkeletonText className={styles.checkoutSkeleton} />
      </output>
    );
  }

  if (props.state === "error" || props.state === "unavailable") {
    return (
      <Notice
        action={props.recovery}
        live={props.state === "error" ? "assertive" : "polite"}
        title={
          props.state === "error"
            ? "Checkout could not be prepared"
            : "Checkout unavailable"
        }
        tone={props.state === "error" ? "danger" : "warning"}
      >
        {props.message}
      </Notice>
    );
  }

  return (
    <div className={styles.checkout}>
      {props.action}
      {props.note ? <p className={styles.checkoutNote}>{props.note}</p> : null}
    </div>
  );
}
