import type { ReactNode, SVGProps } from "react";

import { classNames } from "./classNames";
import styles from "./brand.module.css";

type GlyphProps = Omit<
  SVGProps<SVGSVGElement>,
  | "aria-describedby"
  | "aria-hidden"
  | "aria-label"
  | "aria-labelledby"
  | "children"
  | "focusable"
  | "role"
  | "tabIndex"
  | "viewBox"
>;

function DecorativeGlyph({
  className,
  children,
  viewBox,
  ...props
}: GlyphProps & {
  children: ReactNode;
  viewBox: string;
}) {
  return (
    <svg
      {...props}
      aria-hidden="true"
      className={classNames(styles.glyph, className)}
      focusable="false"
      viewBox={viewBox}
    >
      {children}
    </svg>
  );
}

export function NodeGlyph(props: GlyphProps) {
  return (
    <DecorativeGlyph {...props} viewBox="0 0 24 24">
      <circle cx="12" cy="12" r="7" fill="none" stroke="currentColor" strokeWidth="2" />
      <circle cx="12" cy="12" r="2.5" fill="currentColor" />
    </DecorativeGlyph>
  );
}

export function LinkGlyph(props: GlyphProps) {
  return (
    <DecorativeGlyph {...props} viewBox="0 0 64 24">
      <circle cx="8" cy="12" r="4" fill="currentColor" />
      <path d="M12 12h40" fill="none" stroke="currentColor" strokeLinecap="round" strokeWidth="2" />
      <circle cx="56" cy="12" r="4" fill="none" stroke="currentColor" strokeWidth="2" />
    </DecorativeGlyph>
  );
}

export function InterfaceGlyph(props: GlyphProps) {
  return (
    <DecorativeGlyph {...props} viewBox="0 0 48 24">
      <path
        d="M6 5v14M42 5v14M6 12h12m12 0h12"
        fill="none"
        stroke="currentColor"
        strokeLinecap="round"
        strokeWidth="2"
      />
      <rect
        x="18"
        y="7"
        width="12"
        height="10"
        rx="2"
        fill="none"
        stroke="currentColor"
        strokeWidth="2"
      />
    </DecorativeGlyph>
  );
}

export function GateGlyph(props: GlyphProps) {
  return (
    <DecorativeGlyph {...props} viewBox="0 0 32 32">
      <path
        d="M8 4v24m16-24v24M8 10h10m-4 6h10m-16 6h10"
        fill="none"
        stroke="currentColor"
        strokeLinecap="round"
        strokeWidth="2"
      />
    </DecorativeGlyph>
  );
}

/** Observation is deliberately not drawn as a success check. */
export function ObservedGlyph(props: GlyphProps) {
  return (
    <DecorativeGlyph {...props} viewBox="0 0 32 32">
      <circle
        cx="16"
        cy="16"
        r="11"
        fill="none"
        stroke="currentColor"
        strokeDasharray="3 3"
        strokeWidth="2"
      />
      <circle cx="16" cy="16" r="6" fill="none" stroke="currentColor" strokeWidth="2" />
      <rect x="14" y="14" width="4" height="4" fill="currentColor" />
    </DecorativeGlyph>
  );
}
