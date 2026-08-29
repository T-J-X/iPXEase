import type { ComponentPropsWithRef, ReactNode } from "react";

import clsx from "clsx";

import { Field } from "./Field";
import styles from "./forms.module.css";

export type SelectOption = {
  disabled?: boolean;
  label: string;
  value: string;
};

export type SelectProps = Omit<
  ComponentPropsWithRef<"select">,
  "autoComplete" | "children" | "id" | "name"
> & {
  autoComplete: string;
  error?: ReactNode;
  hint?: ReactNode;
  id: string;
  label: ReactNode;
  name: string;
  options: readonly SelectOption[];
};

export function Select({
  autoComplete,
  className,
  error,
  hint,
  id,
  label,
  name,
  options,
  required,
  ...props
}: SelectProps) {
  return (
    <Field error={error} hint={hint} id={id} label={label} required={required}>
      <select
        autoComplete={autoComplete}
        className={clsx(styles.select, className)}
        id={id}
        name={name}
        required={required}
        {...props}
      >
        {options.map((option) => (
          <option
            disabled={option.disabled}
            key={option.value}
            value={option.value}
          >
            {option.label}
          </option>
        ))}
      </select>
    </Field>
  );
}
