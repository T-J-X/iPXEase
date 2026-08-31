import { test } from "vitest";

type NodeTestBody = () => void | Promise<void>;

/** Registers native-style producer tests with the canonical Vitest unit project. */
export default function nodeTest(name: string, body: NodeTestBody): void {
  // oxlint-disable-next-line vitest/expect-expect, vitest/valid-title -- Producer assertions and titles arrive through this adapter.
  test(name, body);
}
