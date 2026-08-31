// cspell:words unsatisfiable

export type ByteRangeDecision =
  | Readonly<{ state: "full" }>
  | Readonly<{
      state: "partial";
      start: number;
      end: number;
      length: number;
      contentRange: string;
    }>
  | Readonly<{ state: "unsatisfiable"; contentRange: string }>
  | Readonly<{ state: "invalid" }>;

const MAX_RANGE_HEADER_LENGTH = 128;

/**
 * Parses the single byte range supported by S3 GetObject. Multi-range input is
 * rejected instead of being silently reinterpreted.
 */
export function parseSingleByteRange(header: string | null, totalSize: number): ByteRangeDecision {
  if (header === null) return Object.freeze({ state: "full" });
  if (
    !Number.isSafeInteger(totalSize) ||
    totalSize < 1 ||
    header.length > MAX_RANGE_HEADER_LENGTH ||
    header.includes(",")
  ) {
    return Object.freeze({ state: "invalid" });
  }

  const match = /^bytes=(\d*)-(\d*)$/u.exec(header.trim());
  if (match === null) return Object.freeze({ state: "invalid" });
  const rawStart = match[1] ?? "";
  const rawEnd = match[2] ?? "";
  if (rawStart === "" && rawEnd === "") return Object.freeze({ state: "invalid" });

  let start: number;
  let end: number;
  if (rawStart === "") {
    const suffixLength = Number(rawEnd);
    if (!Number.isSafeInteger(suffixLength) || suffixLength <= 0)
      return Object.freeze({ state: "invalid" });
    start = Math.max(0, totalSize - suffixLength);
    end = totalSize - 1;
  } else {
    start = Number(rawStart);
    if (!Number.isSafeInteger(start) || start < 0) return Object.freeze({ state: "invalid" });
    if (start >= totalSize)
      return Object.freeze({
        state: "unsatisfiable",
        contentRange: `bytes */${totalSize}`,
      });
    if (rawEnd === "") {
      end = totalSize - 1;
    } else {
      end = Number(rawEnd);
      if (!Number.isSafeInteger(end) || end < start) return Object.freeze({ state: "invalid" });
      end = Math.min(end, totalSize - 1);
    }
  }

  return Object.freeze({
    state: "partial",
    start,
    end,
    length: end - start + 1,
    contentRange: `bytes ${start}-${end}/${totalSize}`,
  });
}

export function shouldApplyRequestedRange(
  ifRange: string | null,
  currentEtag: string,
  lastModified?: Date,
): boolean {
  if (ifRange === null) return true;
  if (ifRange.startsWith('"') && !ifRange.startsWith("W/")) return ifRange === currentEtag;
  const parsedDate = Date.parse(ifRange);
  if (!Number.isFinite(parsedDate) || lastModified === undefined) return false;
  return Math.floor(lastModified.getTime() / 1_000) * 1_000 <= parsedDate;
}
