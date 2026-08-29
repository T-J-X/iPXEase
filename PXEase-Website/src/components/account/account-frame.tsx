import type { ReactNode } from "react";

import { StatusLabel, type StatusState } from "@/components/ui/StatusLabel";

import styles from "./account.module.css";
import type { AccountTone, EntitlementPresentation } from "./presentation";
import type { SafeProblemViewModel } from "./types";

const STATUS_STATES: Readonly<Record<AccountTone, StatusState>> = {
  danger: "danger",
  neutral: "neutral",
  positive: "success",
  warning: "warning",
};

export interface AccountPageHeaderProps {
  readonly eyebrow: string;
  readonly title: string;
  readonly description: string;
}

export function AccountPageHeader({
  eyebrow,
  title,
  description,
}: AccountPageHeaderProps) {
  return (
    <header className={styles.pageHeader}>
      <p className={styles.eyebrow}>{eyebrow}</p>
      <h1 className={styles.pageTitle}>{title}</h1>
      <p className={styles.pageDeck}>{description}</p>
    </header>
  );
}

export interface AccountSectionProps {
  readonly id?: string;
  readonly title: string;
  readonly description?: string;
  readonly children: ReactNode;
}

export function AccountSection({
  id,
  title,
  description,
  children,
}: AccountSectionProps) {
  return (
    <section className={styles.section} id={id}>
      <div>
        <h2 className={styles.sectionHeading}>{title}</h2>
        {description ? <p className={styles.muted}>{description}</p> : null}
      </div>
      {children}
    </section>
  );
}

export interface AccountStatusProps {
  readonly label: string;
  readonly tone: AccountTone;
  readonly children: ReactNode;
}

export function AccountStatus({ label, tone, children }: AccountStatusProps) {
  return (
    <div className={styles.status}>
      <StatusLabel label={label} state={STATUS_STATES[tone]} />
      <div className={styles.statusText}>{children}</div>
    </div>
  );
}

export interface EntitlementStatusProps {
  readonly presentation: EntitlementPresentation;
}

export function EntitlementStatus({ presentation }: EntitlementStatusProps) {
  return (
    <AccountStatus label={presentation.label} tone={presentation.tone}>
      <p>{presentation.summary}</p>
      {presentation.nextAction ? <p>{presentation.nextAction}</p> : null}
    </AccountStatus>
  );
}

export interface AccountNoticeProps {
  readonly title: string;
  readonly children: ReactNode;
  readonly role?: "status" | "alert";
}

export function AccountNotice({ title, children, role }: AccountNoticeProps) {
  return (
    <div className={styles.notice} role={role}>
      <p className={styles.noticeTitle}>{title}</p>
      {children}
    </div>
  );
}

export function SafeProblemNotice({
  problem,
}: {
  readonly problem: SafeProblemViewModel;
}) {
  return (
    <AccountNotice title={problem.title} role="alert">
      <p>{problem.detail}</p>
      <p>
        Request reference:{" "}
        <span className={styles.requestId} translate="no">
          {problem.requestId}
        </span>
      </p>
      {problem.retryable ? <p>You can retry this request safely.</p> : null}
    </AccountNotice>
  );
}

export interface DefinitionItem {
  readonly label: string;
  readonly value: ReactNode;
}

export function AccountDefinitionList({
  items,
}: {
  readonly items: readonly DefinitionItem[];
}) {
  return (
    <dl className={styles.definitionList}>
      {items.map((item) => (
        <div className={styles.definitionGroup} key={item.label}>
          <dt>{item.label}</dt>
          <dd>{item.value}</dd>
        </div>
      ))}
    </dl>
  );
}
