import type { ReactNode } from "react";

import { Notice } from "./Notice";
import styles from "./sensitive.module.css";

type FreshAuthGateBaseProps = {
  description?: ReactNode;
  title?: ReactNode;
};

export type FreshAuthGateProps =
  | (FreshAuthGateBaseProps & {
      children: ReactNode;
      state: "fresh";
    })
  | (FreshAuthGateBaseProps & {
      action: ReactNode;
      children?: never;
      state: "required";
    })
  | (FreshAuthGateBaseProps & {
      action?: never;
      children?: never;
      state: "pending";
    })
  | (FreshAuthGateBaseProps & {
      action?: ReactNode;
      children?: never;
      state: "error";
    });

export function FreshAuthGate(props: FreshAuthGateProps) {
  if (props.state === "fresh") {
    return <div className={styles.gate}>{props.children}</div>;
  }

  const defaults = {
    error: {
      description:
        "Re-authentication could not be completed. Try again before continuing.",
      title: "Fresh authentication failed",
      tone: "danger" as const,
    },
    pending: {
      description: "Complete the authentication check in the active prompt.",
      title: "Checking your identity…",
      tone: "info" as const,
    },
    required: {
      description:
        "Confirm your identity before this protected information is shown.",
      title: "Confirm your identity",
      tone: "warning" as const,
    },
  }[props.state];

  return (
    <Notice
      action={props.state === "pending" ? undefined : props.action}
      live={props.state === "error" ? "assertive" : "polite"}
      title={props.title ?? defaults.title}
      tone={defaults.tone}
    >
      {props.description ?? defaults.description}
    </Notice>
  );
}
