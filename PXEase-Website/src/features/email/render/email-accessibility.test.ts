import { describe, expect, it } from "vitest";

import { emailColours } from "../../../../emails/theme";

const readablePairs = [
  [emailColours.frost50, emailColours.ink950],
  [emailColours.frost50, emailColours.ink900],
  [emailColours.frost50, emailColours.graphite850],
  [emailColours.steel300, emailColours.graphite850],
  [emailColours.signalCyan, emailColours.ink950],
] as const;

describe("email accessibility tokens", () => {
  it.each(readablePairs)(
    "keeps text contrast above WCAG AA for %s on %s",
    (foreground, background) => {
      expect(contrastRatio(foreground, background)).toBeGreaterThanOrEqual(4.5);
    },
  );
});

function contrastRatio(first: string, second: string): number {
  const firstLuminance = relativeLuminance(first);
  const secondLuminance = relativeLuminance(second);
  const lighter = Math.max(firstLuminance, secondLuminance);
  const darker = Math.min(firstLuminance, secondLuminance);
  return (lighter + 0.05) / (darker + 0.05);
}

function relativeLuminance(hex: string): number {
  const red = colourChannel(hex, 1);
  const green = colourChannel(hex, 3);
  const blue = colourChannel(hex, 5);
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}

function colourChannel(hex: string, offset: number): number {
  const encoded = Number.parseInt(hex.slice(offset, offset + 2), 16) / 255;
  return encoded <= 0.04045 ? encoded / 12.92 : ((encoded + 0.055) / 1.055) ** 2.4;
}
