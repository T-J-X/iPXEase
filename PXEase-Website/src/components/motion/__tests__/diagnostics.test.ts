// cspell:words vars
import { afterEach, describe, expect, it, vi } from "vitest";

import {
  collectBootSignalTriggers,
  findRetainedBootSignalTriggers,
  reportBootSignalTriggerLeaks,
} from "../diagnostics";

describe("Boot Signal trigger diagnostics", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("isolates only the trigger owned by one narrative instance", () => {
    const owned = { vars: { id: "boot-signal:home" } };
    const other = { vars: { id: "another-feature" } };

    expect(collectBootSignalTriggers([owned, other], "boot-signal:home")).toEqual([owned]);
  });

  it("uses instance identity so a Strict Mode remount is not a false leak", () => {
    const oldTrigger = { vars: { id: "boot-signal:home" } };
    const remountedTrigger = { vars: { id: "boot-signal:home" } };

    expect(findRetainedBootSignalTriggers([oldTrigger], [remountedTrigger])).toEqual([]);
    expect(findRetainedBootSignalTriggers([oldTrigger], [oldTrigger])).toEqual([oldTrigger]);
  });

  it("warns when an owned trigger survives non-production cleanup", async () => {
    const retained = { vars: { id: "boot-signal:home" } };
    const warn = vi.spyOn(console, "warn").mockImplementation(() => undefined);

    reportBootSignalTriggerLeaks("boot-signal:home", [retained], () => [retained]);
    await Promise.resolve();

    expect(warn).toHaveBeenCalledWith(
      "[BootSignalNarrative] 1 ScrollTrigger instance(s) retained after cleanup for boot-signal:home.",
    );
  });
});
