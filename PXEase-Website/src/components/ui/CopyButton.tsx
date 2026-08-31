"use client";

import { useEffect, useRef, useState } from "react";

import type { ButtonProps } from "./Button";
import { QuietButton } from "./Button";
import styles from "./controls.module.css";

export type CopyButtonProps = Omit<
  ButtonProps,
  "children" | "isPending" | "onClick" | "pendingLabel"
> & {
  copiedLabel?: string;
  errorLabel?: string;
  label?: string;
  onCopied?: () => void;
  onCopyError?: () => void;
  value: string;
};

type CopyState = "idle" | "copying" | "copied" | "error";

export function CopyButton({
  copiedLabel = "Copied",
  errorLabel = "Copy failed. Select and copy the value manually.",
  label = "Copy",
  onCopied,
  onCopyError,
  value,
  ...props
}: CopyButtonProps) {
  const [state, setState] = useState<CopyState>("idle");
  const resetTimer = useRef<number | null>(null);

  useEffect(() => {
    return () => {
      if (resetTimer.current !== null) {
        window.clearTimeout(resetTimer.current);
      }
    };
  }, []);

  async function copyValue() {
    setState("copying");

    try {
      if (!navigator.clipboard?.writeText) {
        throw new Error("Clipboard API unavailable");
      }

      await navigator.clipboard.writeText(value);
      setState("copied");
      onCopied?.();
    } catch {
      setState("error");
      onCopyError?.();
    }

    if (resetTimer.current !== null) {
      window.clearTimeout(resetTimer.current);
    }

    resetTimer.current = window.setTimeout(() => setState("idle"), 3000);
  }

  const status = state === "copied" ? copiedLabel : state === "error" ? errorLabel : "";

  return (
    <span className={styles.copyControl}>
      <QuietButton
        {...props}
        isPending={state === "copying"}
        onClick={() => void copyValue()}
        pendingLabel="Copying…"
      >
        {state === "copied" ? copiedLabel : label}
      </QuietButton>
      <output aria-live="polite" className={styles.copyStatus}>
        {status}
      </output>
    </span>
  );
}
