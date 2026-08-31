import * as React from "react";

import { LifecyclePreview } from "../components/LifecyclePreview";
import { previewRequest } from "../preview-fixtures";

export default function CommercePreview() {
  return <LifecyclePreview request={previewRequest("purchase_confirmed")} />;
}
