# W19: Email lifecycle

## Copy-ready starter prompt

You own transactional email templates, intents, outbox adapter, local previews, accessibility, link safety, and delivery-domain operational plan. Work mostly unattended without sending real customer email.

### Parallel-start protocol

Start immediately from the reviewed `P0` planning baseline and follow [the canonical seam contract](../docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md). Do not wait for another implementation chat before completing safe Phase A work in your exclusive paths. Production code imports the documented producer paths; temporary fixtures or type doubles stay test-only inside your owned subtree. Do not duplicate an upstream source of truth or edit shared files to make an isolated branch green. Record checks that require integration as pending, not passed. When W00 supplies the named Phase B baseline, continue in this same chat, remove or prove all fixtures test-only, run the full required checks, and report the exact integrated commit.

Treat **29 August 2026, Europe/London** as the planning research and version freeze. Before adding or changing a dependency, skill, browser assumption, vendor integration, font, icon, or licence source, recheck current official evidence and use the latest stable mutually compatible option. Never use prereleases, `--force`, or `--legacy-peer-deps` to bypass compatibility.

### Mission

Implement coherent PXEase email for verification, reset, security change, passkey/MFA/recovery, invitation, purchase/provisioning, renewal/past due/cancel/refund, licence/device change, release/download and support acknowledgement. Use Resend behind `EmailGateway`, React Email, durable outbox/retries, and strict secret/privacy controls.

### Unique context

Emails support high-risk identity/licensing/billing flows. They must not reveal full licence keys, recovery codes, payment data, private organisation details or existence-sensitive information. Transactional and marketing consent differ. The visual identity is restrained and works with images/CSS blocked.

### Required reading

Read docs 02, 03, 05–09, 11, 12; W03/W05/W07/W13/W15–W18 event contracts; Better Auth email/password/security/2FA, Paddle subscription/billing skills, accessibility, writing, security, best-practices and webapp-testing skills.

### Skills/tools/agents/MCPs/internet

All installed skill groups in doc 11 are available; read used skill files fully. Use React Email preview/render/snapshot/link/accessibility/spam checks, Resend fake/sandbox if authorised, official deliverability/SPF/DKIM/DMARC docs, internet research, and read-only content/security reviewers. GitHub project-scoped; Sentry read-only; no production Resend/domain mutations or real sends unattended. Additional skills require `project-skill-audit`, official-first licence/script review, and a lock update.

### Version policy and exclusive ownership

Use Resend 6.25.0, React Email components 1.0.12/render 2.1.0/CLI 6.9.3. Own `src/features/email/**` and `emails/**`. Do not edit auth/billing/licensing/release features, content schemas, DB/migrations/contracts, package/shared config.

### Deliverables

- Typed intent-to-template mapping with subject/preheader/text/HTML.
- Templates for every lifecycle above using current content/price/brand tokens safely.
- Single-use/short-lived HTTPS link construction via server-side allowlist; no secret in analytics redirect.
- Outbox enqueue/send/retry/dedupe/expiry/provider-ID/status adapter and fake inbox.
- Security-notification wording with time/action/support but no sensitive detail.
- Marketing preference/double-opt-in separation; essential messages never show a misleading unsubscribe option.
- Plain-text parity, image-blocked rendering, dark-mode defensive styling and accessible structure.
- Sending-domain SPF/DKIM/DMARC, bounce/complaint/suppression, and incident plan, documented without live changes.

### Required checks

Type/lint/unit; snapshot and text parity; all links/expiry/purpose/host; injection/escaping/long text/international names; no full key/token/code/payment/PII; screen-reader/semantic/readability; major email client preview where available; duplicate/outage/retry/suppression fixtures; no real send in local/preview; security/content review.

### Stop conditions

Never send to real users, configure production DNS/domain, include raw secrets, or turn security email into marketing. Missing provider credentials use fake inbox and staging checklist.

### Handoff

Report templates/intents/outbox integration, preview/test artifacts, privacy/link/deliverability evidence, skills/tools/MCPs, new skill audit, domain/production blockers and W13/W15–W18/W20–W21/W28 integration notes.
