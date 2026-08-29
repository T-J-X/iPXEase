import type { ComponentPropsWithRef, ReactNode } from "react";

import clsx from "clsx";

import styles from "./controls.module.css";

type ButtonAppearance = "primary" | "secondary" | "quiet" | "danger";

export type ButtonProps = Omit<ComponentPropsWithRef<"button">, "children"> & {
  children: ReactNode;
  isPending?: boolean;
  pendingLabel?: string;
};

type ButtonBaseProps = ButtonProps & {
  appearance: ButtonAppearance;
};

function ButtonBase({
  "aria-label": ariaLabel,
  appearance,
  children,
  className,
  disabled,
  isPending = false,
  pendingLabel = "Working…",
  type = "button",
  ...props
}: ButtonBaseProps) {
  return (
    <button
      {...props}
      aria-label={isPending ? pendingLabel : ariaLabel}
      aria-busy={isPending || undefined}
      className={clsx(styles.button, className)}
      data-appearance={appearance}
      data-pending={isPending || undefined}
      disabled={disabled || isPending}
      type={type}
    >
      <span className={styles.buttonContent}>{children}</span>
      {isPending ? (
        <span aria-hidden="true" className={styles.pendingContent}>
          <span className={styles.spinner} />
          {pendingLabel}
        </span>
      ) : null}
      {isPending ? (
        <output className="ipx-sr-only">{pendingLabel}</output>
      ) : null}
    </button>
  );
}

export function PrimaryButton(props: ButtonProps) {
  return <ButtonBase appearance="primary" {...props} />;
}

export function SecondaryButton(props: ButtonProps) {
  return <ButtonBase appearance="secondary" {...props} />;
}

export function QuietButton(props: ButtonProps) {
  return <ButtonBase appearance="quiet" {...props} />;
}

export function DangerButton(props: ButtonProps) {
  return <ButtonBase appearance="danger" {...props} />;
}
