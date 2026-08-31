import { setupServer } from "msw/node";

import { vendorHandlers } from "./handlers";

export const vendorFakeServer = setupServer(...vendorHandlers);
