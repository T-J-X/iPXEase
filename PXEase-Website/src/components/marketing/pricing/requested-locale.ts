const DEFAULT_PRICING_LOCALE = "en-GB";
const LANGUAGE_TAG = /^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$/;

/**
 * Selects one bounded BCP 47 candidate for W16. W16/Paddle remains the
 * localisation authority and may return an unsupported-locale result.
 */
export function requestedPricingLocale(acceptLanguage: string | null): string {
  if (!acceptLanguage) {
    return DEFAULT_PRICING_LOCALE;
  }

  let bestCandidate:
    { locale: string; quality: number; sourceIndex: number } | undefined;

  for (const [sourceIndex, entry] of acceptLanguage
    .slice(0, 512)
    .split(",")
    .entries()) {
    const [languageRange, ...parameters] = entry.split(";");
    const candidate = languageRange?.trim();

    if (!candidate || candidate.length > 35 || !LANGUAGE_TAG.test(candidate)) {
      continue;
    }

    const qualityParameter = parameters
      .map((parameter) => parameter.trim())
      .find((parameter) =>
        parameter.toLocaleLowerCase("en-GB").startsWith("q="),
      );
    const qualityValue = qualityParameter?.slice(2);

    if (
      qualityValue !== undefined &&
      !/^(?:0(?:\.\d{0,3})?|1(?:\.0{0,3})?)$/.test(qualityValue)
    ) {
      continue;
    }

    const quality = qualityValue === undefined ? 1 : Number(qualityValue);

    if (quality === 0) {
      continue;
    }

    try {
      const locale = Intl.getCanonicalLocales(candidate)[0];

      if (
        locale &&
        (!bestCandidate ||
          quality > bestCandidate.quality ||
          (quality === bestCandidate.quality &&
            sourceIndex < bestCandidate.sourceIndex))
      ) {
        bestCandidate = { locale, quality, sourceIndex };
      }
    } catch {
      // Continue to the next candidate; malformed request data is untrusted.
    }
  }

  return bestCandidate?.locale ?? DEFAULT_PRICING_LOCALE;
}
