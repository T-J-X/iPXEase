# PXEase website architecture and parallel delivery pack

**Status:** architecture complete enough to begin implementation; no website runtime has been scaffolded yet.  
**Research/version freeze:** 29 August 2026, Europe/London.  
**Product spelling:** **PXEase**.

This folder is the source of truth for one website containing:

- a highly distinctive public product, pricing, business, support, and download experience;
- secure registration, login, passkey/MFA, account, billing, organisation, device, download, and licence-key experiences;
- the future identity and entitlement boundary used by the native PXEase macOS app.

It does **not** contain or plan a browser-hosted version of PXEase. The application remains native SwiftUI/AppKit. Website screenshots and claims must stay decoupled from the current app UI because the native product will be redesigned.

## Read in this order

1. [North star and product contract](docs/00-NORTH-STAR-AND-PRODUCT-CONTRACT.md)
2. [System architecture](docs/01-SYSTEM-ARCHITECTURE.md)
3. [Experience and brand direction](docs/02-EXPERIENCE-AND-BRAND-DIRECTION.md)
4. [Routes, content, pricing, and claims](docs/03-ROUTES-CONTENT-PRICING-AND-CLAIMS.md)
5. [Design system, motion, and media](docs/04-DESIGN-SYSTEM-MOTION-AND-MEDIA.md)
6. [Identity, account, and security](docs/05-IDENTITY-ACCOUNT-AND-SECURITY.md)
7. [Commerce, licensing, and downloads](docs/06-COMMERCE-LICENSING-AND-DOWNLOADS.md)
8. [Data, API, and event contracts](docs/07-DATA-API-AND-EVENT-CONTRACTS.md)
9. [Platform, delivery, and operations](docs/08-PLATFORM-DELIVERY-AND-OPERATIONS.md)
10. [Quality, responsive, and launch gates](docs/09-QUALITY-RESPONSIVE-AND-LAUNCH-GATES.md)
11. [Roadmap and decisions](docs/10-ROADMAP-AND-DECISIONS.md)
12. [Skills, tools, MCPs, and dependency lock](docs/11-SKILLS-TOOLS-MCPS-AND-DEPENDENCIES.md)
13. [Parallel execution map](docs/12-PARALLEL-EXECUTION-MAP.md)
14. [Review protocol](docs/13-REVIEW-PROTOCOL.md)
15. [Research sources](docs/14-RESEARCH-SOURCES.md)
16. [Parallel-start and seam contracts](docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md)

The copy-ready, mostly unattended task prompts live in [workstreams](workstreams/README.md). Each prompt is a complete assignment with product context, skills, tools, internet/MCP policy, exclusive path ownership, dependencies, validation, stop conditions, and a handoff format.

## Decision snapshot

| Concern    | Decision                                                                                                |
| ---------- | ------------------------------------------------------------------------------------------------------- |
| Framework  | Next.js 16.3.3 App Router with React 19.2.8                                                             |
| Language   | TypeScript 6.0.3, the newest release accepted by the current TypeScript-ESLint peer range               |
| Styling    | Tailwind CSS 4.3.3 plus first-party CSS variables and bespoke components; no template UI kit            |
| Motion     | CSS for micro-interactions; GSAP 3.15.0 + ScrollTrigger for one signature narrative only                |
| Identity   | Better Auth 1.7.2, passkeys, verified email, password fallback, TOTP/recovery codes, organisations      |
| Data       | Neon-managed PostgreSQL 18, Drizzle ORM, pooled runtime connection and direct migration connection      |
| Commerce   | Paddle Billing as merchant of record and payment/subscription authority                                 |
| Licensing  | Keygen as provisional licence/activation authority; never invent home-grown DRM cryptography            |
| Hosting    | Vercel for the Next.js app; object storage/CDN for signed and notarised release artifacts               |
| Email      | Resend plus React Email                                                                                 |
| Security   | OWASP ASVS 5 Level 2 baseline, with stronger controls for licences, signing, billing, and admin actions |
| Containers | No Docker for normal development/deployment; use managed previews and isolated test databases           |

The exact package and skill inventory is in [the dependency lock plan](docs/11-SKILLS-TOOLS-MCPS-AND-DEPENDENCIES.md). “Latest” always means the latest **stable, mutually compatible** release verified on 29 August 2026. The plan forbids `--force`, `--legacy-peer-deps`, prerelease drift, and silently accepting an unsupported peer graph.

## Design benchmark rule

The owner’s directional references are Bolder Apps’ home, Patriot Dreams, and React Native pages. PXEase takes only their confidence, scale, asymmetry, product-media rhythm, scroll pacing, and explanatory progression. The required result has more modern typography, more refined and varied information-led sections, stronger product truth, better compact composition, smaller route-scoped scripts/fonts, and complete accessibility/static fallbacks. Copying the references’ red/black treatment, phone/terrain imagery, logo or transition geometry, repeated card grids, arbitrary colour-word headlines, copy, code, or section order is prohibited. The detailed translation is in docs 02–04.

## Parallel execution rule

Create all tasks immediately from the reviewed planning baseline. [Parallel-start and seam contracts](docs/15-PARALLEL-START-AND-SEAM-CONTRACTS.md) lets every task perform independent work in a disjoint path while [the execution map](docs/12-PARALLEL-EXECUTION-MAP.md) controls merge, integrated-test, live-audit, and remediation gates. One owner retains exclusive write authority for every path.

## Product truth rule

The native app is unfinished. No page may imply that an unverified feature, download, platform, boot family, security capability, or support promise is available. Public copy must come from a typed claims ledger with `verified`, `planned`, or `unavailable` status. Only `verified` claims may render as shipped functionality.
