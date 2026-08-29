import * as React from "react";

import { LifecyclePreview } from "../components/LifecyclePreview";
import { previewRequest } from "../preview-fixtures";

export default function MarketingConsentPreview() {
  return <LifecyclePreview request={previewRequest("marketing_double_opt_in_requested")} />;
}
