import * as React from "react";

import { LifecyclePreview } from "../components/LifecyclePreview";
import { previewRequest } from "../preview-fixtures";

export default function LicensingReleasePreview() {
  return <LifecyclePreview request={previewRequest("download_ready")} />;
}
