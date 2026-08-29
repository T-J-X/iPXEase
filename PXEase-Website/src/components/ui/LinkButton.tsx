import type { ComponentPropsWithRef, ReactNode } from "react";

import clsx from "clsx";

import styles from "./controls.module.css";

export type LinkButtonAppearance = "primary" | "secondary" | "quiet";

type LinkButtonBaseProps = Omit<
  ComponentPropsWithRef<"a">,
  "children" | "href"
> & {
  appearance?: LinkButtonAppearance;
  children: ReactNode;
};

type LinkButtonState =
  { disabled: true; href?: string } | { disabled?: false; href: string };

export type LinkButtonProps = LinkButtonBaseProps & LinkButtonState;

type NamedLinkButtonProps = Omit<LinkButtonBaseProps, "appearance"> &
  LinkButtonState;

export function LinkButton({
  appearance = "secondary",
  children,
  className,
  disabled = false,
  href,
  onClick,
  tabIndex,
  ...props
}: LinkButtonProps) {
  return (
    <a
      {...props}
      aria-disabled={disabled || undefined}
      className={clsx(styles.linkButton, className)}
      data-appearance={appearance}
      href={disabled ? undefined : href}
      onClick={
        disabled
          ? (event) => {
              event.preventDefault();
            }
          : onClick
      }
      tabIndex={disabled ? -1 : tabIndex}
    >
      {children}
    </a>
  );
}

export function PrimaryLinkButton(props: NamedLinkButtonProps) {
  return <LinkButton appearance="primary" {...props} />;
}

export function SecondaryLinkButton(props: NamedLinkButtonProps) {
  return <LinkButton appearance="secondary" {...props} />;
}

export function QuietLinkButton(props: NamedLinkButtonProps) {
  return <LinkButton appearance="quiet" {...props} />;
}
