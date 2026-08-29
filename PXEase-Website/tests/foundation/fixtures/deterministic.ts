export const FIXED_INSTANT = new Date("2026-08-29T09:00:00.000Z");

export interface Clock {
  now(): Date;
}

export interface IdGenerator {
  next(prefix?: string): string;
}

export class DeterministicClock implements Clock {
  #milliseconds: number;

  constructor(start: Date = FIXED_INSTANT) {
    this.#milliseconds = start.getTime();
  }

  now(): Date {
    return new Date(this.#milliseconds);
  }

  advanceBy(milliseconds: number): Date {
    if (!Number.isSafeInteger(milliseconds) || milliseconds < 0) {
      throw new RangeError("Clock advances must be non-negative safe integers.");
    }

    this.#milliseconds += milliseconds;
    return this.now();
  }
}

export class DeterministicIdGenerator implements IdGenerator {
  #sequence = 0;

  constructor(private readonly namespace = "synthetic") {}

  next(prefix = "id"): string {
    this.#sequence += 1;
    return `${this.namespace}-${prefix}-${String(this.#sequence).padStart(4, "0")}`;
  }
}

/** Mulberry32 is small, deterministic, and suitable only for synthetic test ordering. */
export function createDeterministicRandom(seed: number): () => number {
  let state = seed >>> 0;

  return () => {
    state += 0x6d2b79f5;
    let value = state;
    value = Math.imul(value ^ (value >>> 15), value | 1);
    value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
    return ((value ^ (value >>> 14)) >>> 0) / 4_294_967_296;
  };
}

export function deterministicShuffle<T>(values: readonly T[], seed: number): T[] {
  const random = createDeterministicRandom(seed);
  const shuffled = [...values];

  for (let index = shuffled.length - 1; index > 0; index -= 1) {
    const replacement = Math.floor(random() * (index + 1));
    const currentValue = shuffled[index]!;
    shuffled[index] = shuffled[replacement]!;
    shuffled[replacement] = currentValue;
  }

  return shuffled;
}
