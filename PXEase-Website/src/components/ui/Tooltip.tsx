import {
  cloneElement,
  type ComponentPropsWithoutRef,
  type ReactElement,
  type ReactNode,
} from "react";

import clsx from "clsx";

import styles from "./tooltip.module.css";

type TooltipTriggerProps = {
  "aria-describedby"?: string | undefined;
};

export type TooltipProps = Omit<
  ComponentPropsWithoutRef<"span">,
  "children" | "content"
> & {
  children: ReactElement<TooltipTriggerProps>;
  content: ReactNode;
  id: string;
  placement?: "block-end" | "block-start";
};

function joinIds(...ids: Array<string | undefined>) {
  const uniqueIds = new Set(
    ids.flatMap((value) => value?.split(/\s+/).filter(Boolean) ?? []),
  );

  return [...uniqueIds].join(" ") || undefined;
}

export function Tooltip({
  children,
  className,
  content,
  id,
  placement = "block-start",
  ...props
}: TooltipProps) {
  const trigger = cloneElement(children, {
    "aria-describedby": joinIds(children.props["aria-describedby"], id),
  });

  return (
    <span
      {...props}
      className={clsx(styles.anchor, className)}
      data-placement={placement}
    >
      {trigger}
      <span className={styles.tooltip} id={id} role="tooltip">
        {content}
      </span>
    </span>
  );
}
