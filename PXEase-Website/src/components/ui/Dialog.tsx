"use client";

import {
  type KeyboardEvent,
  type MouseEvent,
  type ReactNode,
  type RefObject,
  useEffect,
  useId,
  useRef,
} from "react";

import styles from "./dialog.module.css";

export type DialogProps = {
  actions?: ReactNode;
  children?: ReactNode;
  closeLabel?: string;
  description?: ReactNode;
  dismissal?: "escape-only" | "escape-and-backdrop";
  initialFocusRef?: RefObject<HTMLElement | null> | undefined;
  onOpenChange: (open: boolean) => void;
  open: boolean;
  returnFocusRef?: RefObject<HTMLElement | null> | undefined;
  title: ReactNode;
};

export function Dialog({
  actions,
  children,
  closeLabel = "Close",
  description,
  dismissal = "escape-and-backdrop",
  initialFocusRef,
  onOpenChange,
  open,
  returnFocusRef,
  title,
}: DialogProps) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const capturedReturnFocus = useRef<HTMLElement | null>(null);
  const titleId = useId();
  const descriptionId = useId();

  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) {
      return;
    }

    if (open && !dialog.open) {
      capturedReturnFocus.current =
        returnFocusRef?.current ??
        (document.activeElement instanceof HTMLElement
          ? document.activeElement
          : null);
      dialog.showModal();

      queueMicrotask(() => {
        if (!dialog.open) {
          return;
        }

        const firstFocusable = dialog.querySelector<HTMLElement>(
          "button:not(:disabled), a[href], input:not(:disabled), select:not(:disabled), textarea:not(:disabled), [tabindex]:not([tabindex='-1'])",
        );
        const preferredFocus = initialFocusRef?.current;
        const focusTarget =
          preferredFocus?.matches(
            ":disabled, [aria-disabled='true'], [inert]",
          ) === false
            ? preferredFocus
            : firstFocusable;
        focusTarget?.focus();
      });
    } else if (!open && dialog.open) {
      dialog.close();
    }
  }, [initialFocusRef, open, returnFocusRef]);

  function restoreFocus() {
    queueMicrotask(() => {
      (returnFocusRef?.current ?? capturedReturnFocus.current)?.focus();
    });
  }

  function handleBackdropClick(event: MouseEvent<HTMLDialogElement>) {
    if (
      dismissal === "escape-and-backdrop" &&
      event.target === event.currentTarget
    ) {
      event.currentTarget.close();
    }
  }

  function handleKeyDown(event: KeyboardEvent<HTMLDialogElement>) {
    if (event.key === "Escape" && !event.defaultPrevented) {
      onOpenChange(false);
    }
  }

  /* oxlint-disable jsx-a11y/no-noninteractive-element-interactions -- Native dialog backdrop clicks complement its cancel event and explicit Escape handler. */
  return (
    <dialog
      aria-describedby={description ? descriptionId : undefined}
      aria-labelledby={titleId}
      className={styles.dialog}
      onCancel={() => onOpenChange(false)}
      onClick={handleBackdropClick}
      onKeyDown={handleKeyDown}
      onClose={() => {
        if (open) {
          onOpenChange(false);
        }
        restoreFocus();
      }}
      ref={dialogRef}
    >
      <div className={styles.frame}>
        <header className={styles.header}>
          <span className={styles.heading}>
            <h2 className={styles.title} id={titleId}>
              {title}
            </h2>
            {description ? (
              <p className={styles.description} id={descriptionId}>
                {description}
              </p>
            ) : null}
          </span>
          <button
            className={styles.closeButton}
            onClick={() => dialogRef.current?.close()}
            type="button"
          >
            {closeLabel}
          </button>
        </header>
        {children ? <div className={styles.body}>{children}</div> : null}
        {actions ? <footer className={styles.actions}>{actions}</footer> : null}
      </div>
    </dialog>
  );
  /* oxlint-enable jsx-a11y/no-noninteractive-element-interactions */
}
