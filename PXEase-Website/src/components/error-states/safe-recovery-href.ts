const LOCAL_RECOVERY_PATH = /^\/(?!\/)[A-Za-z0-9/_-]*$/;

export function toSafeRecoveryHref(
  value: string,
  fallback = "/support",
): string {
  return LOCAL_RECOVERY_PATH.test(value) ? value : fallback;
}
