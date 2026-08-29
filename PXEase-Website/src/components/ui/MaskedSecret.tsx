"use client";

import type { ReactNode } from "react";

import { PrimaryButton, QuietButton } from "./Button";
import { CopyButton } from "./CopyButton";
import { Notice } from "./Notice";
import styles from "./sensitive.module.css";

type MaskedSecretBaseProps = {
  helpText?: ReactNode;
  label: ReactNode;
  maskedValue: string;
};

export type MaskedSecretProps =
  | (MaskedSecretBaseProps & {
      onReveal: () => void;
      revealLabel?: string;
      state: "masked";
    })
  | (MaskedSecretBaseProps & {
      state: "pending";
    })
  | (MaskedSecretBaseProps & {
      onMask: () => void;
      state: "revealed";
      value: string;
    })
  | (MaskedSecretBaseProps & {
      error: ReactNode;
      onRetry?: () => void;
      state: "error";
    });

export function MaskedSecret(props: MaskedSecretProps) {
  const displayedValue =
    props.state === "revealed" ? props.value : props.maskedValue;

  return (
    <div className={styles.secret}>
      <header className={styles.secretHeader}>
        <strong className={styles.secretLabel}>{props.label}</strong>
        {props.state === "revealed" ? (
          <span className="ipx-type-label">Revealed</span>
        ) : (
          <span className="ipx-type-label">Masked</span>
        )}
      </header>
      <p className={styles.secretValue} translate="no">
        {displayedValue}
      </p>
      {props.helpText ? (
        <p className={styles.secretHelp}>{props.helpText}</p>
      ) : null}
      {props.state === "error" ? (
        <Notice
          action={
            props.onRetry ? (
              <QuietButton onClick={props.onRetry}>Try again</QuietButton>
            ) : undefined
          }
          live="assertive"
          title="The secret remains masked"
          tone="danger"
        >
          {props.error}
        </Notice>
      ) : null}
      <div className={styles.secretActions}>
        {props.state === "masked" ? (
          <PrimaryButton onClick={props.onReveal}>
            {props.revealLabel ?? "Reveal secret"}
          </PrimaryButton>
        ) : null}
        {props.state === "pending" ? (
          <PrimaryButton isPending pendingLabel="Confirming…">
            Reveal secret
          </PrimaryButton>
        ) : null}
        {props.state === "revealed" ? (
          <>
            <CopyButton value={props.value} />
            <QuietButton onClick={props.onMask}>Mask again</QuietButton>
          </>
        ) : null}
      </div>
    </div>
  );
}
