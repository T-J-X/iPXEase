import * as React from "react";

import { LifecyclePreview } from "../components/LifecyclePreview";
import { previewRequest } from "../preview-fixtures";

export default function OrganisationsPreview() {
  return <LifecyclePreview request={previewRequest("organisation_invitation_created")} />;
}
