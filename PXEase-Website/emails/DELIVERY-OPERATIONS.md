# Email delivery operations plan

Status: plan only. No Resend account, production domain, DNS record, webhook or customer delivery was changed during Phase A.

Research and version freeze: 29 August 2026, Europe/London.

## Domain and reputation boundary

Use a dedicated transactional subdomain, proposed as `mail.ipxease.com`, while the website and account remain on `https://ipxease.com`. Use a separate subdomain such as `updates.ipxease.com` before optional product email reaches meaningful volume. The final names require domain-owner and brand approval.

Proposed sender identities:

- essential lifecycle: `IPXEase <account@mail.ipxease.com>`;
- support acknowledgement: `IPXEase Support <support@mail.ipxease.com>` after the reply workflow exists; and
- optional product email: a sender on `updates.ipxease.com`, never the essential sender.

The application must use configured, verified sender values. It must not derive `From`, `Reply-To` or headers from customer input. Keep Resend open and click tracking disabled for transactional mail. In particular, reset, verification, invitation and download links must never be rewritten through an analytics redirect.

## Human-controlled DNS rollout

An authorised operator performs these steps in a production change window:

1. Inventory every legitimate sender for `ipxease.com` and its subdomains.
2. Add the approved sending subdomain in Resend. Copy the SPF and DKIM records returned by Resend exactly; do not invent record names or values in source.
3. Ensure each hostname has one valid SPF record. Merge authorised mechanisms instead of publishing multiple SPF records.
4. Verify SPF and DKIM in Resend, then verify alignment from received message headers in controlled mailboxes.
5. Configure a dedicated Return-Path subdomain if approved, and verify its provider-issued records.
6. Publish DMARC reporting with `p=none` only after the sender inventory is complete. Route aggregate reports to a monitored security mailbox or approved processor with a documented retention period.
7. Review alignment and unknown-source reports across normal sending volume. Move deliberately through quarantine percentages before `p=reject`; do not advance while a legitimate source is misaligned.
8. Enforce TLS in Resend after controlled compatibility checks.
9. Repeat the process independently for an optional-product subdomain. Do not share reputation merely for convenience.

The precise DNS change set, TTL, rollback record set, DMARC reporting address and enforcement schedule remain production blockers. They belong in an approved operational change, not this repository.

## Provider configuration

- Keep the Resend API key in the server secret manager. Use the narrowest available sending permission and rotate it under the production secret procedure.
- Never expose the key to browser code, React Email previews, logs, exceptions, Sentry context or test fixtures.
- Send both reviewed HTML and plain text. Do not rely on provider-generated plain text.
- Use an opaque `email/...` idempotency key on every request. Resend retains idempotency keys for 24 hours; PostgreSQL remains the durable dedupe authority beyond that window.
- Do not send customer identifiers, email addresses, action tokens or private business data in provider tags or custom headers.
- Keep API calls outside the database transaction. Use a bounded timeout and the durable worker retry policy.
- Verify webhook signatures against the raw request body before parsing. Persist the provider event ID for replay protection, then apply events idempotently.
- Subscribe only to operationally required events: sent, delivered, delivery delayed, bounced, complained, failed and suppressed, plus suppression additions/removals if used for local synchronisation.

## Bounce, complaint and suppression handling

| Signal                                         | Local action                                                                                      | Retry policy                            | Follow-up                                             |
| ---------------------------------------------- | ------------------------------------------------------------------------------------------------- | --------------------------------------- | ----------------------------------------------------- |
| Permanent bounce                               | Mark the delivery bounced and suppress the address                                                | Do not retry                            | Surface a safe account remediation path after sign-in |
| Complaint                                      | Suppress optional product email immediately and stop further sends to that address pending review | Do not retry                            | Review content, consent evidence and sending source   |
| Provider suppression                           | Record the provider status without copying the address into logs                                  | Do not retry                            | Reconcile local and provider suppression state        |
| Delivery delayed or transient provider failure | Keep the job pending                                                                              | Bounded exponential backoff with jitter | Alert on age or volume threshold                      |
| Invalid request, sender or domain              | Mark failed and stop the affected drain                                                           | Do not retry blindly                    | Correct configuration through a reviewed change       |
| Quota or authentication failure                | Pause delivery and alert                                                                          | Do not loop                             | Operator investigates account, key and quota state    |

Suppression is a delivery-safety control, not a marketing preference. Marketing opt-out must be honoured even when an address is otherwise deliverable. Essential messages do not show an unsubscribe option, but they also must not override a hard bounce or complaint and repeatedly target an undeliverable address.

Never remove a suppression simply because a customer asks. First verify control of the address through the approved account recovery path and resolve the original reason. Provider removal does not guarantee delivery.

## Monitoring and privacy

Monitor aggregate counts and ratios by environment, intent family and safe status code. Alerts should cover queue age, exhausted retries, provider authentication/domain failures, bounce or complaint spikes, suppression growth, duplicate provider IDs and webhook lag. Do not put recipient addresses, names, organisation data, URLs with query strings, message bodies or tokens in metric labels or log fields.

Store only the durable fields required by W05: opaque job/dedupe identifiers, intent kind, attempt and lease state, expiry, safe provider ID, timestamps and coarse status/reason code. Recipient handling, retention and deletion follow the application data-classification policy. Provider dashboard access must use least privilege and audited operator accounts.

## Incident plan

1. Pause the affected worker or intent family. Do not fall back to a direct provider call.
2. Preserve safe queue, provider and deployment evidence without copying message content or action URLs.
3. If a key may be exposed, revoke it in Resend, rotate the server secret and redeploy before resuming.
4. If SPF, DKIM or DMARC fails, stop sending from the affected domain and restore the last approved DNS state.
5. If duplicate mail appears, retain the jobs, provider IDs and idempotency keys, then isolate whether the lease, durable dedupe or provider window failed.
6. If sensitive content was sent, treat it as a privacy/security incident. Email cannot be recalled reliably. Disable the template, assess recipients and token revocation, and follow the incident notification process.
7. If complaints or bounces spike, pause the source, confirm consent/category routing and review recent content before resuming.
8. Reconcile ambiguous jobs against provider status before retrying. Record the operator decision and evidence.
9. Resume gradually after a reviewed fix, then complete a post-incident review with prevention actions.

## Production enablement checklist

- [ ] Final sending and optional-product subdomains approved.
- [ ] Resend production account, region and data-processing terms approved.
- [ ] SPF, DKIM, Return-Path and staged DMARC records reviewed and changed by an authorised operator.
- [ ] Tracking disabled for all essential mail and confirmed from received headers/links.
- [ ] Restricted API key and webhook secret installed through the secret manager.
- [ ] Signed webhook ingestion, replay protection and suppression projection integrated with W05/W07.
- [ ] Every template passed HTML/plain-text snapshots, link policy, privacy, accessibility and controlled-client previews.
- [ ] Marketing legal footer, verified business contact details, consent evidence and one-step preference path approved with W03/W21.
- [ ] On-call alerts, runbook access and provider-status reconciliation tested.
- [ ] Staging sandbox used only with an explicit recipient allowlist and operator authorisation.
- [ ] Production sending approved separately. No approval is implied by merging code.

## Official sources

Accessed 29 August 2026:

- [Resend: verified domains](https://resend.com/docs/dashboard/domains/introduction)
- [Resend: add and verify a domain](https://resend.com/docs/add-a-domain)
- [Resend: DMARC](https://resend.com/docs/dashboard/domains/dmarc)
- [Resend: custom Return-Path](https://resend.com/docs/dashboard/domains/custom-return-path)
- [Resend: TLS](https://resend.com/docs/dashboard/domains/tls)
- [Resend: open and click tracking](https://resend.com/docs/dashboard/domains/tracking)
- [Resend: idempotency keys](https://resend.com/docs/dashboard/emails/idempotency-keys)
- [Resend: bounces](https://resend.com/docs/dashboard/emails/email-bounces)
- [Resend: suppressions](https://resend.com/docs/dashboard/emails/email-suppressions)
- [Resend: webhook event types](https://resend.com/docs/webhooks/event-types)
- [Resend: webhook verification](https://resend.com/docs/webhooks/verify-webhooks-requests)
- [IETF RFC 7208: SPF](https://www.rfc-editor.org/rfc/rfc7208)
- [IETF RFC 6376: DKIM](https://www.rfc-editor.org/rfc/rfc6376)
- [IETF RFC 9989: DMARC](https://www.rfc-editor.org/rfc/rfc9989)
- [IETF RFC 9990: DMARC aggregate reporting](https://www.rfc-editor.org/rfc/rfc9990)
