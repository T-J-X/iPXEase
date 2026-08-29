import { NATIVE_OAUTH_SCOPES } from "@/lib/security/authorize";

export const STANDARD_OIDC_SCOPES = ["openid", "profile", "email", "offline_access"] as const;

export const IPXEASE_NATIVE_OAUTH_SCOPES = Object.freeze([
  ...STANDARD_OIDC_SCOPES,
  ...NATIVE_OAUTH_SCOPES,
] as const);

/**
 * Provider code is intentionally not mounted while this contract is disabled.
 * Adding the Better Auth plugin would expose protocol endpoints immediately.
 */
export const NATIVE_OAUTH_PROVIDER_CONTRACT = Object.freeze({
  enabled: false,
  applicationType: "native" as const,
  responseTypes: Object.freeze(["code"] as const),
  grantTypes: Object.freeze(["authorization_code", "refresh_token"] as const),
  tokenEndpointAuthMethod: "none" as const,
  pkce: Object.freeze({
    required: true,
    methods: Object.freeze(["S256"] as const),
  }),
  dynamicClientRegistration: false,
  productionClientRegistered: false,
  redirectURI: null,
  scopes: IPXEASE_NATIVE_OAUTH_SCOPES,
  activationBlocker: "native_redirect_uri_not_approved" as const,
});

export type NativeOAuthProviderContract = typeof NATIVE_OAUTH_PROVIDER_CONTRACT;
