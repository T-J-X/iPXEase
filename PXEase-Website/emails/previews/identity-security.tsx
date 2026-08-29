import * as React from "react";

import { LifecyclePreview } from "../components/LifecyclePreview";
import { previewRequest } from "../preview-fixtures";

export default function IdentitySecurityPreview() {
  return <LifecyclePreview request={previewRequest("password_reset_completed")} />;
}
