import type { ComponentPropsWithRef, ReactNode } from "react";

import clsx from "clsx";

import { Field } from "./Field";
import styles from "./forms.module.css";

export type CodePurpose = "one-time-code" | "recovery-code" | "licence-key";

export type CodeFieldProps = Omit<
  ComponentPropsWithRef<"input">,
  | "autoCapitalize"
  | "autoComplete"
  | "id"
  | "inputMode"
  | "name"
  | "spellCheck"
  | "type"
> & {
  error?: ReactNode;
  hint?: ReactNode;
  id: string;
  label: ReactNode;
  name: string;
  purpose: CodePurpose;
};

export function CodeField({
  className,
  error,
  hint,
  id,
  label,
  name,
  purpose,
  required,
  ...props
}: CodeFieldProps) {
  const isOneTimeCode = purpose === "one-time-code";

  return (
    <Field error={error} hint={hint} id={id} label={label} required={required}>
      <input
        autoCapitalize="none"
        autoComplete={isOneTimeCode ? "one-time-code" : "off"}
        className={clsx(styles.input, "ipx-type-data", className)}
        id={id}
        inputMode={isOneTimeCode ? "numeric" : "text"}
        name={name}
        required={required}
        spellCheck={false}
        type="text"
        {...props}
      />
    </Field>
  );
}
