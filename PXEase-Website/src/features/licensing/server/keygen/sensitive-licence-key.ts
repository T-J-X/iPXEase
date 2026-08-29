import { enforceLicensingServerOnly } from "../only";
enforceLicensingServerOnly();

const inspectSymbol = Symbol.for("nodejs.util.inspect.custom");

export interface SensitiveLicenceKey {
  readonly suffix: string;
  readonly redacted: "[REDACTED LICENCE KEY]";
  expose<T>(consumer: (key: string) => T): T;
  toJSON(): "[REDACTED LICENCE KEY]";
  toString(): "[REDACTED LICENCE KEY]";
}

export function createSensitiveLicenceKey(value: string): SensitiveLicenceKey {
  if (value.length < 6 || value.length > 4_096 || /[\r\n\0]/u.test(value)) {
    throw new TypeError("Keygen returned an invalid licence key");
  }

  const suffix = value.slice(-6);
  const redacted = "[REDACTED LICENCE KEY]" as const;
  let retainedValue: string | null = value;
  let consumed = false;

  return Object.freeze({
    suffix,
    redacted,
    expose<T>(consumer: (key: string) => T): T {
      if (consumed || retainedValue === null) {
        throw new Error("Sensitive licence key has already been consumed");
      }
      consumed = true;
      const disclosedValue = retainedValue;
      retainedValue = null;
      return consumer(disclosedValue);
    },
    toJSON: () => redacted,
    toString: () => redacted,
    [inspectSymbol]: () => redacted,
  });
}

export function maskLicenceKeySuffix(suffix: string): string {
  if (!/^[A-Za-z0-9_-]{4,12}$/u.test(suffix)) {
    throw new TypeError("Invalid masked licence-key suffix");
  }

  return `••••‑••••‑${suffix}`;
}
