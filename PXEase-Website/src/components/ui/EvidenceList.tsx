import type { ComponentPropsWithRef, Key, ReactNode } from "react";

import clsx from "clsx";

import { StatusLabel, type StatusState } from "./StatusLabel";
import styles from "./data.module.css";

export type EvidenceItem = {
  detail?: ReactNode;
  id: Key;
  label: ReactNode;
  state?: StatusState;
  status?: ReactNode;
  value: ReactNode;
};

export type EvidenceListProps = Omit<
  ComponentPropsWithRef<"ul">,
  "children"
> & {
  items: readonly EvidenceItem[];
};

export function EvidenceList({
  className,
  items,
  ...props
}: EvidenceListProps) {
  return (
    <ul className={clsx(styles.evidenceList, className)} {...props}>
      {items.map((item) => (
        <li className={styles.evidenceRow} key={item.id}>
          <p className={styles.evidenceTerm}>{item.label}</p>
          <div className={styles.evidenceContent}>
            {item.status ? (
              <StatusLabel
                label={item.status}
                state={item.state ?? "neutral"}
              />
            ) : null}
            <p className={styles.evidenceValue}>{item.value}</p>
            {item.detail ? (
              <p className={styles.evidenceDetail}>{item.detail}</p>
            ) : null}
          </div>
        </li>
      ))}
    </ul>
  );
}
