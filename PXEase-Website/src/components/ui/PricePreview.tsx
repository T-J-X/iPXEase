import type { ReactNode } from "react";

import { Notice } from "./Notice";
import { SkeletonText } from "./Skeleton";
import styles from "./commerce.module.css";

type PricePreviewBaseProps = {
  label: string;
};

export type PricePreviewProps =
  | (PricePreviewBaseProps & {
      state: "loading";
    })
  | (PricePreviewBaseProps & {
      amount: string;
      cadence?: string;
      note: ReactNode;
      state: "ready";
    })
  | (PricePreviewBaseProps & {
      message: ReactNode;
      recovery?: ReactNode;
      state: "unavailable";
    })
  | (PricePreviewBaseProps & {
      message: ReactNode;
      recovery?: ReactNode;
      state: "error";
    });

export function PricePreview(props: PricePreviewProps) {
  if (props.state === "loading") {
    return (
      <output aria-busy="true" className={styles.price}>
        <span className="ipx-sr-only">Loading price…</span>
        <span className={styles.priceLabel}>{props.label}</span>
        <SkeletonText className={styles.priceSkeletonAmount} />
        <SkeletonText className={styles.priceSkeletonNote} />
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
            ? "Price could not be loaded"
            : "Price unavailable"
        }
        tone={props.state === "error" ? "danger" : "warning"}
      >
        {props.message}
      </Notice>
    );
  }

  return (
    <div className={styles.price}>
      <span className={styles.priceLabel}>{props.label}</span>
      <span className={styles.priceLine}>
        <span className={styles.priceAmount}>{props.amount}</span>
        {props.cadence ? (
          <span className={styles.priceCadence}>{props.cadence}</span>
        ) : null}
      </span>
      <p className={styles.priceNote}>{props.note}</p>
    </div>
  );
}
