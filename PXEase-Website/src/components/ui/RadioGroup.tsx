import type { ChangeEventHandler, ReactNode } from "react";

import { InlineError } from "./Field";
import styles from "./forms.module.css";

export type RadioOption = {
  description?: ReactNode;
  disabled?: boolean;
  id: string;
  label: ReactNode;
  value: string;
};

type RadioGroupBaseProps = {
  error?: ReactNode;
  hint?: ReactNode;
  id: string;
  legend: ReactNode;
  name: string;
  options: readonly RadioOption[];
  required?: boolean;
};

type ControlledRadioGroupProps = {
  defaultValue?: never;
  onChange: ChangeEventHandler<HTMLInputElement>;
  value: string;
};

type UncontrolledRadioGroupProps = {
  defaultValue?: string;
  onChange?: ChangeEventHandler<HTMLInputElement>;
  value?: never;
};

export type RadioGroupProps = RadioGroupBaseProps &
  (ControlledRadioGroupProps | UncontrolledRadioGroupProps);

export function RadioGroup({
  defaultValue,
  error,
  hint,
  id,
  legend,
  name,
  onChange,
  options,
  required,
  value,
}: RadioGroupProps) {
  const hintId = hint ? `${id}-hint` : undefined;
  const errorId = error ? `${id}-error` : undefined;
  const describedBy = [hintId, errorId].filter(Boolean).join(" ") || undefined;

  return (
    <fieldset
      aria-describedby={describedBy}
      aria-errormessage={errorId}
      aria-invalid={error ? true : undefined}
      className={styles.fieldset}
      id={id}
    >
      <legend className={styles.legend}>{legend}</legend>
      {hint ? (
        <p className={styles.hint} id={hintId}>
          {hint}
        </p>
      ) : null}
      <div className={styles.options}>
        {options.map((option) => {
          const optionId = `${id}-${option.id}`;
          const selectionProps =
            value === undefined
              ? { defaultChecked: defaultValue === option.value }
              : { checked: value === option.value };

          return (
            <label className={styles.choice} htmlFor={optionId} key={option.id}>
              <input
                {...selectionProps}
                disabled={option.disabled}
                id={optionId}
                name={name}
                onChange={onChange}
                required={required}
                type="radio"
                value={option.value}
              />
              <span className={styles.choiceText}>
                <span>{option.label}</span>
                {option.description ? (
                  <span className={styles.optionDescription}>{option.description}</span>
                ) : null}
              </span>
            </label>
          );
        })}
      </div>
      {error ? <InlineError id={errorId}>{error}</InlineError> : null}
    </fieldset>
  );
}
