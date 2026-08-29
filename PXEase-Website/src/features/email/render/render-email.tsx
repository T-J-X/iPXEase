import { render } from "@react-email/render";
import * as React from "react";

import { IPXEaseEmail } from "../../../../emails/components/IPXEaseEmail";
import type { RenderedEmail } from "../model/delivery";
import { assertRenderedEmailPolicy } from "../security/rendered-email-policy";
import { buildEmailCopy } from "../templates/catalogue";
import type { EmailTemplateRequest } from "../templates/template-types";

export async function renderEmail(request: EmailTemplateRequest): Promise<RenderedEmail> {
  const copy = buildEmailCopy(request);
  const element = <IPXEaseEmail copy={copy} />;
  const [html, text] = await Promise.all([
    render(element, { pretty: true }),
    render(element, { plainText: true }),
  ]);

  const rendered: RenderedEmail = {
    category: copy.category,
    templateId: request.templateId,
    subject: copy.subject,
    preheader: copy.preheader,
    html,
    text,
  };

  assertRenderedEmailPolicy(rendered, copy);
  return rendered;
}
