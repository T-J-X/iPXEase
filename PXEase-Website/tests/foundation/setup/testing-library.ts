// oxlint-disable-next-line import/no-unassigned-import -- Registers DOM matchers by side effect.
import "@testing-library/jest-dom/vitest";

import { cleanup } from "@testing-library/react";
import { afterEach } from "vitest";

afterEach(() => {
  cleanup();
});
