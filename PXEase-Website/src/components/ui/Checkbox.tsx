import type { ComponentPropsWithRef, ReactNode } from "react";

import { InlineError } from "./Field";
import styles from "./forms.module.css";

export type CheckboxProps = Omit<
  ComponentPropsWithRef<"input">,
  "id" | "name" | "type"
> & {
  error?: ReactNode;
  hint?: ReactNode;
  id: string;
  label: ReactNode;
  name: string;
};

export function Checkbox({
  "aria-describedby": ariaDescribedBy,
  "aria-errormessage": ariaErrorMessage,
  "aria-invalid": ariaInvalid,
  className,
  error,
  hint,
  id,
  label,
  name,
  ...props
}: CheckboxProps) {
  const hintId = hint ? `${id}-hint` : undefined;
  const errorId = error ? `${id}-error` : undefined;
  const describedBy =
    [ariaDescribedBy, hintId, errorId]
      .flatMap((value) => value?.split(/\s+/).filter(Boolean) ?? [])
      .filter((value, index, values) => values.indexOf(value) === index)
      .join(" ") || undefined;

  return (
    <div className={styles.field}>
      <label className={styles.choice} htmlFor={id}>
        <input
          {...props}
          aria-describedby={describedBy}
          aria-errormessage={errorId ?? ariaErrorMessage}
          aria-invalid={error ? true : ariaInvalid}
          className={className}
          id={id}
          name={name}
          type="checkbox"
        />
        <span className={styles.choiceText}>
          <span>{label}</span>
          {hint ? (
            <span className={styles.optionDescription} id={hintId}>
              {hint}
            </span>
          ) : null}
        </span>
      </label>
      {error ? <InlineError id={errorId}>{error}</InlineError> : null}
    </div>
  );
}
