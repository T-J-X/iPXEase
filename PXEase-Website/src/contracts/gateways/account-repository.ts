import type { SecuritySummaryDto, SessionSummaryDto } from "../auth";
import type { ProfileDto } from "../account";
import type { IsoDateTime, LocaleCode, SessionId, UserId } from "../shared";

export interface UpdateProfileRecord {
  readonly displayName: string;
  readonly locale: LocaleCode;
  readonly expectedVersion: bigint;
  readonly updatedAt: IsoDateTime;
}

export interface AccountRepository {
  getProfile(userId: UserId): Promise<ProfileDto | undefined>;
  updateProfile(userId: UserId, update: UpdateProfileRecord): Promise<ProfileDto | undefined>;
  getSecuritySummary(userId: UserId): Promise<SecuritySummaryDto>;
  listSessions(userId: UserId): Promise<readonly SessionSummaryDto[]>;
  revokeSession(userId: UserId, sessionId: SessionId): Promise<boolean>;
  revokeOtherSessions(userId: UserId, currentSessionId: SessionId): Promise<number>;
}
