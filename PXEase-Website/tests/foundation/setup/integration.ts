import { afterEach, beforeEach } from "vitest";

import { resetVendorScenario } from "../fixtures/msw/scenario";

beforeEach(() => {
  process.env.TZ = "UTC";
  resetVendorScenario();
});

afterEach(() => {
  resetVendorScenario();
});
