export interface BreadcrumbItem {
  readonly href?: string;
  readonly label: string;
}

export interface RouteSectionItem {
  readonly id: string;
  readonly label: string;
}

export interface PublicRouteNavigationModel {
  readonly breadcrumbs: readonly BreadcrumbItem[];
  readonly currentLabel: string;
  readonly sections: readonly RouteSectionItem[];
}

type RegisteredRoute = Readonly<{
  label: string;
  parent?: BreadcrumbItem;
  sections?: readonly RouteSectionItem[];
}>;

const PUBLIC_ROUTES: Readonly<Record<string, RegisteredRoute>> = {
  "/product": {
    label: "Product",
    sections: [
      { id: "product-short-answer", label: "What it controls" },
      { id: "product-control-boundaries", label: "Boundaries" },
      { id: "profile-recipe-title", label: "Profiles" },
      { id: "windows-path-title", label: "Windows route" },
      { id: "product-dossier-title", label: "Requirements" },
    ],
  },
  "/workflow": {
    label: "Workflow",
    sections: [
      { id: "discover", label: "Discover" },
      { id: "prepare", label: "Prepare" },
      { id: "publish", label: "Publish" },
      { id: "observe", label: "Observe" },
      { id: "diagnose-recover", label: "Recover" },
    ],
  },
  "/pricing": {
    label: "Pricing",
    sections: [
      { id: "commercial-register-title", label: "Plans" },
      { id: "commercial-terms-title", label: "Terms" },
      { id: "pricing-faq-title", label: "FAQ" },
    ],
  },
  "/business": {
    label: "Business",
    sections: [
      { id: "business-operating-title", label: "Operating model" },
      { id: "offline-title", label: "Offline boundary" },
      { id: "procurement-title", label: "Procurement" },
      { id: "business-faq-title", label: "FAQ" },
    ],
  },
  "/download": {
    label: "Download",
    sections: [
      { id: "release-state-heading", label: "Release state" },
      { id: "release-record-heading", label: "Release record" },
    ],
  },
  "/release-notes": {
    label: "Release Notes",
    sections: [
      { id: "release-notes-heading", label: "Overview" },
      { id: "release-ledger-heading", label: "Release ledger" },
    ],
  },
  "/security": {
    label: "Security",
    sections: [
      { id: "trust-boundary", label: "Trust boundary" },
      { id: "current-controls", label: "Current controls" },
      { id: "evidence", label: "Evidence" },
      { id: "limitations", label: "Limitations" },
      { id: "report", label: "Report a concern" },
    ],
  },
  "/support": {
    label: "Support",
    sections: [
      { id: "choose-a-path", label: "Choose a path" },
      { id: "self-service", label: "Self-service" },
      { id: "current-state", label: "Product state" },
      { id: "questions", label: "Questions" },
      { id: "contact", label: "Contact" },
    ],
  },
  "/support/licensing": {
    label: "Licensing Help",
    parent: { href: "/support", label: "Support" },
    sections: [
      { id: "start", label: "Start here" },
      { id: "current-rights", label: "Current rights" },
      { id: "key-safety", label: "Key safety" },
      { id: "activation-device", label: "Devices" },
      { id: "release-access", label: "Release access" },
      { id: "planned", label: "Planned" },
    ],
  },
  "/support/contact": {
    label: "Contact Support",
    parent: { href: "/support", label: "Support" },
    sections: [
      { id: "scope", label: "Scope" },
      { id: "privacy", label: "Privacy" },
      { id: "contact-form", label: "Contact form" },
      { id: "service-boundary", label: "Service boundary" },
    ],
  },
  "/legal/privacy": {
    label: "Privacy",
    parent: { label: "Legal" },
  },
  "/legal/terms": {
    label: "Terms",
    parent: { label: "Legal" },
  },
  "/legal/eula": {
    label: "EULA",
    parent: { label: "Legal" },
  },
  "/legal/refunds": {
    label: "Refunds",
    parent: { label: "Legal" },
  },
  "/legal/third-party-notices": {
    label: "Third-party Notices",
    parent: { label: "Legal" },
  },
};

function safePathSegment(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch {
    return value;
  }
}

function createModel(route: RegisteredRoute): PublicRouteNavigationModel {
  return {
    breadcrumbs: [
      { href: "/", label: "Home" },
      ...(route.parent ? [route.parent] : []),
      { label: route.label },
    ],
    currentLabel: route.label,
    sections: route.sections ?? [],
  };
}

export function getPublicRouteNavigationModel(pathname: string): PublicRouteNavigationModel | null {
  const normalisedPath = pathname.length > 1 ? pathname.replace(/\/+$/u, "") : pathname;
  if (normalisedPath === "/") return null;

  const registeredRoute = PUBLIC_ROUTES[normalisedPath];
  if (registeredRoute) return createModel(registeredRoute);

  const releaseNoteMatch = /^\/release-notes\/([^/]+)$/u.exec(normalisedPath);
  if (releaseNoteMatch) {
    const version = safePathSegment(releaseNoteMatch[1] ?? "");
    return createModel({
      label: `Release ${version}`,
      parent: { href: "/release-notes", label: "Release Notes" },
      sections: [
        { id: "release-note-record-heading", label: "Identity" },
        { id: "known-limitations-heading", label: "Limitations" },
        { id: "release-sources-heading", label: "Evidence" },
      ],
    });
  }

  return null;
}
