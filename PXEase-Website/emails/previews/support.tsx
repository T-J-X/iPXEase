import * as React from "react";

import { LifecyclePreview } from "../components/LifecyclePreview";
import { previewRequest } from "../preview-fixtures";

export default function SupportPreview() {
  return <LifecyclePreview request={previewRequest("support_request_acknowledged")} />;
}
