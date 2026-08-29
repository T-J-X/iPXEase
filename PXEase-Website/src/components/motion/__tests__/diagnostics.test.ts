import { describe, expect, it } from "vitest";

import {
  collectBootSignalTriggers,
  findRetainedBootSignalTriggers,
} from "../diagnostics";

describe("Boot Signal trigger diagnostics", () => {
  it("isolates only the trigger owned by one narrative instance", () => {
    const owned = { vars: { id: "boot-signal:home" } };
    const other = { vars: { id: "another-feature" } };

    expect(
      collectBootSignalTriggers([owned, other], "boot-signal:home"),
    ).toEqual([owned]);
  });

  it("uses instance identity so a Strict Mode remount is not a false leak", () => {
    const oldTrigger = { vars: { id: "boot-signal:home" } };
    const remountedTrigger = { vars: { id: "boot-signal:home" } };

    expect(
      findRetainedBootSignalTriggers([oldTrigger], [remountedTrigger]),
    ).toEqual([]);
    expect(findRetainedBootSignalTriggers([oldTrigger], [oldTrigger])).toEqual([
      oldTrigger,
    ]);
  });
});
