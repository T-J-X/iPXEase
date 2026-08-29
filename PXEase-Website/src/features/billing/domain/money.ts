import type { MoneyAmount } from "./types";

const ZERO_DECIMAL_CURRENCIES = new Set(["CLP", "JPY", "KRW"]);

export function currencyFractionDigits(currencyCode: string): number {
  return ZERO_DECIMAL_CURRENCIES.has(currencyCode.toUpperCase()) ? 0 : 2;
}

export function parseMinorUnits(money: MoneyAmount): bigint {
  if (!/^-?\d+$/.test(money.amount)) {
    throw new TypeError("Money amount must be a minor-unit integer string");
  }
  return BigInt(money.amount);
}

export function formatMinorUnits(money: MoneyAmount, locale: string): string {
  const fractionDigits = currencyFractionDigits(money.currencyCode);
  const minorUnits = parseMinorUnits(money);
  const absolute = minorUnits < 0n ? -minorUnits : minorUnits;
  if (absolute > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new RangeError("Money amount exceeds safe formatting bounds");
  }
  const divisor = 10 ** fractionDigits;
  const numeric = (Number(absolute) / divisor) * (minorUnits < 0n ? -1 : 1);

  return new Intl.NumberFormat(locale, {
    style: "currency",
    currency: money.currencyCode,
    minimumFractionDigits: fractionDigits,
    maximumFractionDigits: fractionDigits,
  }).format(numeric);
}

export function annualComparison(
  monthly: MoneyAmount,
  annual: MoneyAmount,
): {
  annualisedMonthly: MoneyAmount;
  savings: MoneyAmount;
} | null {
  if (monthly.currencyCode !== annual.currencyCode) return null;

  const annualised = parseMinorUnits(monthly) * 12n;
  const annualAmount = parseMinorUnits(annual);
  return {
    annualisedMonthly: {
      amount: annualised.toString(),
      currencyCode: monthly.currencyCode,
    },
    savings: {
      amount: (annualised - annualAmount).toString(),
      currencyCode: monthly.currencyCode,
    },
  };
}
