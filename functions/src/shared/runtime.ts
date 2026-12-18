export const DAWR_REGION = "europe-west3" as const;
export const DAWR_TIME_ZONE = "Africa/Cairo" as const;

export interface ScaffoldStatus {
  readonly ok: true;
  readonly region: typeof DAWR_REGION;
  readonly timeZone: typeof DAWR_TIME_ZONE;
  readonly projectId: string | null;
  readonly authenticated: boolean;
  readonly uid: string | null;
}

/**
 * Builds an unprivileged health payload describing the local/regional runtime identity.
 */
export function buildScaffoldStatus(
  projectId: string | undefined,
  authenticatedUid: string | null,
): ScaffoldStatus {
  const normalizedProjectId =
    projectId !== undefined && projectId.trim().length > 0
      ? projectId.trim()
      : null;

  return {
    ok: true,
    region: DAWR_REGION,
    timeZone: DAWR_TIME_ZONE,
    projectId: normalizedProjectId,
    authenticated: authenticatedUid !== null,
    uid: authenticatedUid,
  };
}
