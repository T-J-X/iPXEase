// integration-seam: These declarations exist only for W08 Phase A type
// checking. W02, W03, W04, and W11 own the real modules and public types.

declare namespace JSX {
  interface Element {}

  interface ElementChildrenAttribute {
    children: unknown;
  }

  interface IntrinsicAttributes {
    key?: string | number;
  }

  interface IntrinsicElements {
    [elementName: string]: any;
  }
}

declare module "react" {
  export type ReactNode = unknown;
}

declare module "react/jsx-runtime" {
  export const Fragment: unique symbol;
  export function jsx(
    type: unknown,
    props: unknown,
    key?: unknown,
  ): JSX.Element;
  export function jsxs(
    type: unknown,
    props: unknown,
    key?: unknown,
  ): JSX.Element;
}

declare module "vitest" {
  export const describe: any;
  export const expect: any;
  export const it: any;
}

declare module "*.module.css" {
  const classes: Readonly<Record<string, string>>;
  export default classes;
}

declare module "@/components/brand/IPXEaseMark" {
  export function IPXEaseMark(): JSX.Element;
}

declare module "@/components/brand/PacketLabel" {
  interface PacketLabelProps {
    readonly children: import("react").ReactNode;
    readonly className?: string | undefined;
    readonly kind?: "evidence" | "gate" | "interface" | "packet";
    readonly state?: "active" | "blocked" | "neutral" | "observed" | "proven";
  }

  export function PacketLabel(props: PacketLabelProps): JSX.Element;
}

declare module "@/components/brand/TopologyTrace" {
  interface TopologyTraceProps {
    readonly className?: string | undefined;
    readonly label?: string;
    readonly outcome?: "blocked" | "observed" | "pending" | "proven";
    readonly stage?: "discover" | "observe" | "prepare" | "publish";
  }

  export function TopologyTrace(props?: TopologyTraceProps): JSX.Element;
}

declare module "@/components/ui/Container" {
  interface ContainerProps {
    readonly children: import("react").ReactNode;
    readonly className?: string | undefined;
    readonly size?: "page" | "wide" | "reading";
  }

  export function Container(props: ContainerProps): JSX.Element;
}

declare module "@/components/ui/LinkButton" {
  interface LinkButtonBaseProps {
    readonly appearance?: "primary" | "secondary" | "quiet";
    readonly children: import("react").ReactNode;
  }

  type LinkButtonProps = LinkButtonBaseProps &
    (
      | {
          readonly disabled: true;
          readonly href?: string;
          readonly onClick?: never;
        }
      | {
          readonly disabled?: false;
          readonly href: string;
          readonly onClick?: unknown;
        }
    );

  export function LinkButton(props: LinkButtonProps): JSX.Element;
}

declare module "@/components/ui/StatusLabel" {
  interface StatusLabelProps {
    readonly detail?: import("react").ReactNode;
    readonly label: import("react").ReactNode;
    readonly live?: "off" | "polite";
    readonly state?: "neutral" | "signal" | "success" | "warning" | "danger";
  }

  export function StatusLabel(props: StatusLabelProps): JSX.Element;
}

declare module "@/components/motion/BootSignalNarrative" {
  export type BootSignalStageId =
    "discover" | "prepare" | "publish" | "observe";

  export interface BootSignalStage<Id extends BootSignalStageId> {
    readonly description: import("react").ReactNode;
    readonly evidence: import("react").ReactNode;
    readonly evidenceLabel: string;
    readonly id: Id;
    readonly label: string;
  }

  export type BootSignalStages = readonly [
    BootSignalStage<"discover">,
    BootSignalStage<"prepare">,
    BootSignalStage<"publish">,
    BootSignalStage<"observe">,
  ];

  export interface BootSignalNarrativeProps {
    readonly className?: string | undefined;
    readonly eyebrow: string;
    readonly id?: string;
    readonly productMedia: import("react").ReactNode;
    readonly productMediaCaption: import("react").ReactNode;
    readonly signalAperture: import("react").ReactNode;
    readonly stages: BootSignalStages;
    readonly summary: import("react").ReactNode;
    readonly title: string;
  }

  export function BootSignalNarrative(
    props: BootSignalNarrativeProps,
  ): JSX.Element;
}

declare module "@/content/routes" {
  export type RouteId =
    | "home"
    | "product"
    | "workflow"
    | "pricing"
    | "business"
    | "download"
    | "release-notes"
    | "release-note"
    | "security"
    | "support"
    | "support-licensing"
    | "support-contact"
    | "legal-privacy"
    | "legal-terms"
    | "legal-eula"
    | "legal-refunds"
    | "login"
    | "register"
    | "verify-email"
    | "forgot-password"
    | "reset-password"
    | "two-factor"
    | "recovery-code"
    | "passkey-setup"
    | "oauth-consent"
    | "oauth-result"
    | "session-expired"
    | "access-denied"
    | "account"
    | "account-licence"
    | "account-devices"
    | "account-downloads"
    | "account-billing"
    | "account-security"
    | "account-profile"
    | "account-organisation"
    | "account-organisation-billing"
    | "not-found"
    | "global-error";

  export interface RouteRecord {
    readonly id: RouteId;
    readonly label: string;
    readonly path: string;
  }

  export function getRoute(routeId: RouteId): RouteRecord;
  export function resolveRoutePath(routeId: RouteId): string;
}

declare module "@/content/claims" {
  export interface PublicProductClaim {
    readonly detail: string;
    readonly evidencePaths: readonly string[];
    readonly id: string;
    readonly short: string;
    readonly status: "verified" | "planned" | "unavailable";
  }

  export function getVerifiedClaimsForRoute(
    route: string,
  ): PublicProductClaim[];
  export function selectClaimDisclosuresForRoute(
    routeId: import("@/content/routes").RouteId,
  ): PublicProductClaim[];
}

declare module "@/content/home" {
  type RouteId = import("@/content/routes").RouteId;

  interface ClaimBoundCopy {
    readonly claimIds: readonly string[];
    readonly text: string;
  }

  export const homePageContent: {
    readonly closing: {
      readonly body: string;
      readonly claimIds: readonly string[];
      readonly heading: string;
    };
    readonly hero: {
      readonly claimIds: readonly string[];
      readonly eyebrow: string;
      readonly headline: string;
      readonly mediaId: string;
      readonly releaseNotice: string;
      readonly summary: string;
    };
    readonly pointOfView: {
      readonly copy: readonly ClaimBoundCopy[];
      readonly heading: string;
    };
    readonly primaryCta: {
      readonly label: string;
      readonly routeId: RouteId;
    };
    readonly secondaryCta: {
      readonly label: string;
      readonly routeId: RouteId;
    };
  };

  export const homeProofSequence: readonly ClaimBoundCopy[];
  export const homePageLoadingContent: {
    readonly label: string;
    readonly preserveLayout: true;
  };
  export const homePageErrorContent: {
    readonly body: string;
    readonly fallbackRouteId: RouteId;
    readonly heading: string;
    readonly retryLabel: string;
  };
}

declare module "@/content/media" {
  interface ProductMedia {
    readonly alt: string;
    readonly caption: string;
    readonly claimIds: readonly string[];
    readonly id: string;
    readonly kind: "product-preview" | "verified-screenshot";
    readonly nativeVersion: string | null;
    readonly sourcePath: string | null;
    readonly title: string;
  }

  export type MediaPresentation =
    | { readonly media: ProductMedia; readonly status: "approved" }
    | {
        readonly content: { readonly body: string; readonly label: string };
        readonly media: null;
        readonly status: "unavailable";
      };

  export function getMediaPresentationForRoute(
    route: string,
    placement: string,
  ): MediaPresentation;
}

declare module "@/content/pricing" {
  export interface PricingOfferSummary {
    readonly bestFor: string;
    readonly cadenceLabel: string;
    readonly checkoutEnabled: false;
    readonly claimIds: readonly string[];
    readonly displayPrice: string;
    readonly id: "trial" | "personal" | "pro" | "business";
    readonly name: string;
    readonly summary: string;
  }

  export function getPricingOffers(
    view: "home-summary",
  ): readonly PricingOfferSummary[];
}

declare module "@/content/product" {
  interface ClaimBoundCopy {
    readonly claimIds: readonly string[];
    readonly text: string;
  }

  export const productShortAnswer: {
    readonly copy: readonly ClaimBoundCopy[];
    readonly eyebrow: string;
    readonly title: string;
  };

  export const productSituations: readonly {
    readonly claimIds: readonly string[];
    readonly id: string;
    readonly productResponse: string;
    readonly situation: string;
    readonly title: string;
  }[];
}

declare module "@/content/releases" {
  export function getCurrentReleasePresentation(): {
    readonly approvedRelease: null;
    readonly claimIds: readonly string[];
    readonly cta: {
      readonly action: import("@/components/marketing/home/home-page-model").HomeActionIntent;
      readonly label: string;
      readonly routeId: import("@/content/routes").RouteId;
    };
    readonly ctaEnabled: false;
    readonly downloadAvailable: false;
    readonly headline: string;
    readonly state: "prelaunch";
    readonly statusLabel: string;
    readonly summary: string;
  };
}

declare module "@/content/workflow" {
  export const workflowIntroduction: {
    readonly claimIds: readonly string[];
    readonly eyebrow: string;
    readonly headline: string;
    readonly summary: string;
  };

  export const workflowLedger: readonly {
    readonly action: string;
    readonly authority: string;
    readonly blockedState: string;
    readonly claimIds: readonly string[];
    readonly degradedState: string;
    readonly evidence: string;
    readonly id:
      "discover" | "prepare" | "publish" | "observe" | "diagnose-recover";
    readonly input: string;
    readonly nextAction: string;
    readonly purpose: string;
    readonly title: string;
  }[];
}

declare module "@/content/seo" {
  export function getRouteMetadata(route: "/"): unknown;
}
