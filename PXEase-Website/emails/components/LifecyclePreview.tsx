import * as React from "react";

import { buildEmailCopy } from "../../src/features/email/templates/catalogue";
import type { EmailTemplateRequest } from "../../src/features/email/templates/template-types";
import { IPXEaseEmail } from "./IPXEaseEmail";

export function LifecyclePreview({ request }: { readonly request: EmailTemplateRequest }) {
  return <IPXEaseEmail copy={buildEmailCopy(request)} />;
}
