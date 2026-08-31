import type { AuthenticatedPrincipal, GetSecuritySummaryQuery, SecuritySummaryDto } from "./auth";
import type {
  BillingSummaryDto,
  EntitlementSummaryDto,
  GetBillingSummaryQuery,
  GetEntitlementsQuery,
} from "./billing";
import type { GetLicenceSummaryQuery, LicenceSummaryDto } from "./licensing";
import type { ActionResult } from "./problem";
import type { EligibleDownloadDto, GetEligibleDownloadsQuery } from "./releases";
import type { IsoDateTime, LocaleCode } from "./shared";

export interface ProfileDto {
  readonly displayName: string;
  readonly maskedEmail: string;
  readonly locale: LocaleCode;
  readonly emailVerified: boolean;
  readonly createdAt: IsoDateTime;
  readonly updatedAt: IsoDateTime;
}

export interface GetProfileQuery {
  readonly principal: AuthenticatedPrincipal;
}

export interface UpdateProfileCommand {
  readonly principal: AuthenticatedPrincipal;
  readonly displayName: string;
  readonly locale: LocaleCode;
}

export type UpdateProfileResult = ActionResult<ProfileDto>;

export interface AccountOverviewDto {
  readonly profile: ProfileDto;
  readonly entitlements: readonly EntitlementSummaryDto[];
  readonly licences: readonly LicenceSummaryDto[];
  readonly eligibleDownloads: readonly EligibleDownloadDto[];
  readonly billing: BillingSummaryDto;
  readonly security: SecuritySummaryDto;
  readonly generatedAt: IsoDateTime;
}

export interface GetAccountOverviewQuery {
  readonly principal: AuthenticatedPrincipal;
}

/** Canonical subquery bundle used by the account overview application service. */
export interface AccountOverviewQueries {
  readonly profile: GetProfileQuery;
  readonly entitlements: GetEntitlementsQuery;
  readonly licences: GetLicenceSummaryQuery;
  readonly downloads: GetEligibleDownloadsQuery;
  readonly billing: GetBillingSummaryQuery;
  readonly security: GetSecuritySummaryQuery;
}
