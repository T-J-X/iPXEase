"use client";

import { useState, type ComponentPropsWithRef, type ReactNode } from "react";

import { clsx } from "clsx";

import { Field } from "./Field";
import styles from "./forms.module.css";

export type PasswordFieldProps = Omit<
  ComponentPropsWithRef<"input">,
  "autoCapitalize" | "autoComplete" | "id" | "name" | "spellCheck" | "type"
> & {
  error?: ReactNode;
  hint?: ReactNode;
  id: string;
  label?: ReactNode;
  name: string;
  purpose: "current" | "new";
};

export function PasswordField({
  className,
  error,
  hint,
  id,
  label = "Password",
  name,
  purpose,
  required,
  ...props
}: PasswordFieldProps) {
  const [isVisible, setIsVisible] = useState(false);
  const revealLabel = isVisible ? "Hide password" : "Show password";

  return (
    <Field
      controlAfter={
        <button
          aria-controls={id}
          aria-pressed={isVisible}
          className={styles.revealButton}
          onClick={() => setIsVisible((visible) => !visible)}
          type="button"
        >
          {revealLabel}
        </button>
      }
      error={error}
      hint={hint}
      id={id}
      label={label}
      required={required}
    >
      <input
        autoCapitalize="none"
        autoComplete={purpose === "new" ? "new-password" : "current-password"}
        className={clsx(styles.input, className)}
        id={id}
        name={name}
        required={required}
        spellCheck={false}
        type={isVisible ? "text" : "password"}
        {...props}
      />
    </Field>
  );
}
