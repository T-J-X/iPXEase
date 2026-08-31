# W12 Phase B test matrix

<!-- cspell:words bfcache -->

Run this matrix only against the W00-named integrated baseline with W04, W07,
W13, W01, and W06 present. Use synthetic accounts and secrets throughout.

## Automated browser flows

| Route or ceremony | Required outcomes                                                                                                                              |
| ----------------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| Register          | success, field validation, duplicate email generic response, breached password, duplicate submit, rate limit, offline                          |
| Verify email      | verified, expired, replayed, resend generic response, resend rate limit, clean final URL                                                       |
| Login             | passkey explicit and conditional, password success/failure, MFA branch, password-manager fill, duplicate submit, rate limit, offline           |
| Password reset    | request generic response and timing contract, ready, expired, replayed, successful session rotation, clean final URL                           |
| TOTP              | valid, invalid, expired challenge, paste/autofill, rate limit, recovery-code handoff                                                           |
| Recovery code     | valid once, replay denied, malformed, expired challenge, authenticator handoff                                                                 |
| TOTP setup        | password and passkey-only fresh proof, QR/manual key parity, first-code verification, one-time HTTP reveal, save confirmation, bfcache restore |
| Passkey setup     | supported, cancelled, unsupported, duplicate credential, fresh session required, management handoff                                            |
| OAuth             | disabled-by-default, sign-in required, required/optional scopes, allow, deny, expiry, invalid/replayed ceremony, clean result URL              |
| Route states      | session expired safe return, malicious return fallback, access denied generic copy, route error recovery                                       |

Use W13 fakes at the canonical `@/features/auth/public/*` seams. Test doubles
must remain under this test subtree and must never enter a production import.

## Responsive and input coverage

- Capture 320, 360, 768, 1024, and 1440 CSS-pixel widths, plus short landscape.
- Verify 200% and 400% browser zoom with no two-dimensional scrolling.
- Exercise touch targets and software-keyboard viewport changes on iOS Safari and
  Android Chrome.
- Test light, dark, increased contrast, forced colours, reduced transparency,
  and reduced motion.
- Test 30% text expansion, long app/scope labels, font fallback, and browser
  default minimum font sizes.

## Accessibility evidence

- Run axe on every stable state; investigate every finding rather than treating
  the scan as complete coverage.
- Complete every route by keyboard, including error-summary focus, reveal/copy
  controls, OAuth scope choices, passkey cancellation, and focus after retry.
- Spot-check VoiceOver on Safari for labels, required/error relationships,
  status announcements, QR description, recovery-code list, and button pending
  names.
- Confirm paste is never blocked and the single TOTP field uses
  `autocomplete="one-time-code"`.

## Credential and secret evidence

- Test 1Password, Apple Passwords/iCloud Keychain, and browser-native password
  managers for registration, current/new password, conditional passkey, and
  one-time-code behaviour.
- Use Chromium's official virtual WebAuthn authenticator in CI. Record one real
  macOS/iPhone passkey launch check as a release gate.
- Scan browser history, final URLs, HTML, RSC/action payloads, console,
  analytics, error boundaries, snapshots, Cache Storage, IndexedDB,
  local/session storage, and bfcache restores for passwords, verification/reset
  material, TOTP setup keys, recovery codes, assertions, sessions, OAuth codes,
  and licence material.
- For the fixed one-time recovery-code endpoint, verify private no-store headers,
  same-origin CSRF, no redirects, no retries, and no HAR/trace attachment or
  persistence of the transient response body.
- Verify auth responses carry W07's private no-store/no-prefetch headers and
  that auth routes contain no GSAP or marketing animation bundle.

## Timing and manual gates

- W13 owns the enumeration timing API contract. Compare existing/non-existing
  registration, verification resend, login, and reset-request buckets under
  controlled network conditions; W12 validates only identical user-visible
  copy and state transitions.
- Run slow 3G, offline-before-submit, offline-during-submit, timeout, retry, and
  session-expiry cases without leaking vendor or account detail.
- Record browser/OS/password-manager versions and exact integrated commit with
  every manual result.
