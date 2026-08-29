import {
  cloneElement,
  type ComponentPropsWithRef,
  type ReactElement,
  type ReactNode,
} from "react";

import clsx from "clsx";

import styles from "./forms.module.css";

type FieldControlProps = {
  "aria-describedby"?: string | undefined;
  "aria-errormessage"?: string | undefined;
  "aria-invalid"?: boolean | "false" | "true" | undefined;
  id?: string | undefined;
  required?: boolean | undefined;
};

export type FieldProps = Omit<ComponentPropsWithRef<"div">, "children"> & {
  children: ReactElement<FieldControlProps>;
  controlAfter?: ReactNode;
  error?: ReactNode;
  hint?: ReactNode;
  id: string;
  label: ReactNode;
  optionalLabel?: string;
  required?: boolean | undefined;
};

function joinIds(...ids: Array<string | undefined>) {
  const uniqueIds = new Set(
    ids.flatMap((value) => value?.split(/\s+/).filter(Boolean) ?? []),
  );

  return [...uniqueIds].join(" ") || undefined;
}

export function Field({
  children,
  className,
  controlAfter,
  error,
  hint,
  id,
  label,
  optionalLabel = "Optional",
  required = false,
  ...props
}: FieldProps) {
  const hintId = hint ? `${id}-hint` : undefined;
  const errorId = error ? `${id}-error` : undefined;
  const isRequired = required || children.props.required;
  const describedBy = joinIds(
    children.props["aria-describedby"],
    hintId,
    errorId,
  );
  const control = cloneElement(children, {
    "aria-describedby": describedBy,
    "aria-errormessage": errorId ?? children.props["aria-errormessage"],
    "aria-invalid": error ? true : children.props["aria-invalid"],
    id,
    required: isRequired,
  });

  return (
    <div className={clsx(styles.field, className)} {...props}>
      <span className={styles.labelRow}>
        <label className={styles.label} htmlFor={id}>
          {label}
        </label>
        {!isRequired ? (
          <span className={styles.optional}>{optionalLabel}</span>
        ) : null}
      </span>
      {controlAfter ? (
        <span className={styles.controlSlot}>
          {control}
          {controlAfter}
        </span>
      ) : (
        control
      )}
      {hint ? (
        <p className={styles.hint} id={hintId}>
          {hint}
        </p>
      ) : null}
      {error ? <InlineError id={errorId}>{error}</InlineError> : null}
    </div>
  );
}

export type InlineErrorProps = ComponentPropsWithRef<"p">;

export function InlineError({ className, ...props }: InlineErrorProps) {
  return (
    <p className={clsx(styles.error, className)} role="alert" {...props} />
  );
}

export type TextFieldProps = Omit<
  ComponentPropsWithRef<"input">,
  "autoComplete" | "id" | "name" | "type"
> & {
  autoComplete: string;
  error?: ReactNode;
  hint?: ReactNode;
  id: string;
  label: ReactNode;
  name: string;
  type?: "email" | "search" | "tel" | "text" | "url";
};

export function TextField({
  autoComplete,
  className,
  error,
  hint,
  id,
  label,
  name,
  required,
  type = "text",
  ...props
}: TextFieldProps) {
  return (
    <Field error={error} hint={hint} id={id} label={label} required={required}>
      <input
        autoComplete={autoComplete}
        className={clsx(styles.input, className)}
        id={id}
        name={name}
        required={required}
        type={type}
        {...props}
      />
    </Field>
  );
}
