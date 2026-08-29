import { workflowRouteDocument } from "@/components/marketing/product-workflow/content-seams";
import { StructuredData } from "@/components/marketing/product-workflow/structured-data";
import { WorkflowExperience } from "@/components/marketing/product-workflow/workflow-experience";

export const metadata = workflowRouteDocument.metadata;

export default function WorkflowPage() {
  return (
    <>
      <StructuredData values={workflowRouteDocument.structuredData} />
      <WorkflowExperience content={workflowRouteDocument.content} />
    </>
  );
}
