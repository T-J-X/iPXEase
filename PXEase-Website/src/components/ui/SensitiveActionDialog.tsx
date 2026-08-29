"use client";

import { useRef, type ReactNode, type RefObject } from "react";

import { DangerButton, SecondaryButton } from "./Button";
import { Dialog } from "./Dialog";
import styles from "./sensitive.module.css";

export type SensitiveActionDialogProps = {
  cancelLabel?: string;
  confirmLabel: string;
  consequences: readonly SensitiveConsequence[];
  description: ReactNode;
  isPending?: boolean;
  onConfirm: () => void;
  onOpenChange: (open: boolean) => void;
  open: boolean;
  returnFocusRef?: RefObject<HTMLElement | null>;
  title: ReactNode;
};

export type SensitiveConsequence = {
  content: ReactNode;
  id: string;
};

export function SensitiveActionDialog({
  cancelLabel = "Cancel",
  confirmLabel,
  consequences,
  description,
  isPending = false,
  onConfirm,
  onOpenChange,
  open,
  returnFocusRef,
  title,
}: SensitiveActionDialogProps) {
  const safeActionRef = useRef<HTMLButtonElement>(null);

  return (
    <Dialog
      actions={
        <>
          <SecondaryButton
            disabled={isPending}
            onClick={() => onOpenChange(false)}
            ref={safeActionRef}
          >
            {cancelLabel}
          </SecondaryButton>
          <DangerButton
            isPending={isPending}
            onClick={onConfirm}
            pendingLabel="Applying…"
          >
            {confirmLabel}
          </DangerButton>
        </>
      }
      description={description}
      dismissal="escape-only"
      initialFocusRef={safeActionRef}
      onOpenChange={onOpenChange}
      open={open}
      returnFocusRef={returnFocusRef}
      title={title}
    >
      <p className={styles.consequenceIntro}>
        Review the consequences before you continue:
      </p>
      <ul className={styles.consequences}>
        {consequences.map((consequence) => (
          <li key={consequence.id}>{consequence.content}</li>
        ))}
      </ul>
    </Dialog>
  );
}

export const DestructiveActionDialog = SensitiveActionDialog;
