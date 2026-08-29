import type { ComponentPropsWithRef, ReactNode } from "react";

import clsx from "clsx";

import styles from "./feedback.module.css";

export type NoticeTone = "info" | "success" | "warning" | "danger";
export type NoticeLive = "off" | "polite" | "assertive";

export type NoticeProps = Omit<ComponentPropsWithRef<"div">, "title"> & {
  action?: ReactNode;
  live?: NoticeLive;
  title: ReactNode;
  tone?: NoticeTone;
};

const symbols: Record<NoticeTone, string> = {
  danger: "×",
  info: "i",
  success: "✓",
  warning: "!",
};

export function Notice({
  action,
  children,
  className,
  live = "off",
  title,
  tone = "info",
  ...props
}: NoticeProps) {
  return (
    <div
      {...props}
      aria-live={live === "off" ? undefined : live}
      className={clsx(styles.notice, className)}
      data-tone={tone}
      role={
        live === "assertive"
          ? "alert"
          : live === "polite"
            ? "status"
            : undefined
      }
    >
      <span aria-hidden="true" className={styles.noticeSymbol}>
        {symbols[tone]}
      </span>
      <span className={styles.noticeContent}>
        <strong className={styles.noticeTitle}>{title}</strong>
        {children ? (
          <span className={styles.noticeBody}>{children}</span>
        ) : null}
        {action ? <span className={styles.noticeAction}>{action}</span> : null}
      </span>
    </div>
  );
}

export function InfoNotice(props: Omit<NoticeProps, "tone">) {
  return <Notice tone="info" {...props} />;
}

export function SuccessNotice(props: Omit<NoticeProps, "tone">) {
  return <Notice tone="success" {...props} />;
}

export function WarningNotice(props: Omit<NoticeProps, "tone">) {
  return <Notice tone="warning" {...props} />;
}

export function DangerNotice(props: Omit<NoticeProps, "tone">) {
  return <Notice tone="danger" {...props} />;
}
