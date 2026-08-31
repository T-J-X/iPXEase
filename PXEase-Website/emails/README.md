# IPXEase lifecycle email

This directory contains the React Email presentation layer and synthetic local previews for IPXEase lifecycle email. Production rendering and delivery orchestration live under `src/features/email`.

## Safety boundary

- Local and preview work uses `FakeInbox` and `@example.invalid` recipients.
- No preview imports or calls Resend.
- The Resend adapter cannot be configured for development, test or preview environments.
- Action links are HTTPS, purpose-bound, single-use and time-limited. The preview links use the reserved `.invalid` domain.
- Essential email has no unsubscribe wording. Optional product email always links to preference management.
- Templates contain no images, remote fonts, tracking pixels, analytics redirect links or attachments.
- Subjects never contain a person, organisation, licence, device, transaction or support-request detail.

## Template coverage

The exhaustive catalogue covers:

- email verification, password reset and email change;
- password, passkey, two-step verification, recovery and session security notices;
- organisation invitation creation, acceptance and withdrawal, plus member role, removal and ownership security notices;
- purchase confirmation and delayed or completed licence provisioning;
- renewal, past-due, scheduled cancellation, completed cancellation and refund states;
- licence rotation/revocation and device activation/deactivation;
- release availability, authorised download readiness and release withdrawal;
- support acknowledgement; and
- marketing double opt-in and preference confirmation, kept separate from essential email.

`emails/preview-fixtures.ts` provides synthetic, international and safely preformatted values for every catalogue entry. The six files in `emails/previews` expose representative family previews to the React Email CLI.

## Local preview after C1

W01 owns package scripts and dependencies. Once its integrated baseline includes the approved scripts, use:

```sh
npm run email:dev
```

Exported HTML and plain text must go to an ignored temporary directory, never into production source. Do not use `npx` or another command that can fetch an unreviewed package at runtime.

The approved dependency versions are React Email 6.9.3, including its consolidated component surface, and render 2.1.0 with React and React DOM 19.2.8. The separately published components 1.0.12 package is deprecated and intentionally omitted. Package changes remain W01-owned.

## Review expectations

Before production enablement, render every template to HTML and plain text, review snapshots, run link and sensitive-content policy tests, and inspect representative outputs with CSS and images blocked. Major-client previews require an approved external preview service or controlled test accounts; they are not claimed by the local CLI alone.

See [DELIVERY-OPERATIONS.md](./DELIVERY-OPERATIONS.md) for the sending-domain, suppression and incident plan.
