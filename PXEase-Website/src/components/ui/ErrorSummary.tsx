import type { ComponentPropsWithRef } from "react";

import clsx from "clsx";

import styles from "./forms.module.css";

export type ErrorSummaryItem = {
  fieldId: string;
  message: string;
};

export type ErrorSummaryProps = Omit<
  ComponentPropsWithRef<"div">,
  "children"
> & {
  errors: readonly ErrorSummaryItem[];
  headingLevel?: "h2" | "h3" | "h4";
  title?: string;
};

export function ErrorSummary({
  className,
  errors,
  headingLevel = "h2",
  title = "Check the highlighted fields",
  ...props
}: ErrorSummaryProps) {
  if (errors.length === 0) {
    return null;
  }

  const Heading = headingLevel;

  return (
    <div
      className={clsx(styles.summary, className)}
      role="alert"
      tabIndex={-1}
      {...props}
    >
      <Heading className={styles.summaryTitle}>{title}</Heading>
      <ul className={styles.summaryList}>
        {errors.map((error) => (
          <li key={error.fieldId}>
            <a href={`#${error.fieldId}`}>{error.message}</a>
          </li>
        ))}
      </ul>
    </div>
  );
}
