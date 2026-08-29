export interface SafeSentryBuildOptions {
  readonly authToken?: string;
  readonly org?: string;
  readonly project?: string;
  readonly silent: true;
  readonly telemetry: false;
  readonly sourcemaps: {
    readonly deleteSourcemapsAfterUpload: true;
  };
  readonly webpack: {
    readonly automaticVercelMonitors: false;
    readonly treeshake: {
      readonly removeDebugLogging: true;
      readonly removeTracing: true;
    };
  };
}

/**
 * Root configuration remains an integration patch. Never pass the returned
 * object until the owner has selected the Sentry project and residency.
 */
export function createSafeSentryBuildOptions(input: {
  readonly authToken?: string;
  readonly org?: string;
  readonly project?: string;
}): SafeSentryBuildOptions {
  return {
    ...input,
    silent: true,
    telemetry: false,
    sourcemaps: { deleteSourcemapsAfterUpload: true },
    webpack: {
      automaticVercelMonitors: false,
      treeshake: {
        removeDebugLogging: true,
        removeTracing: true,
      },
    },
  };
}
